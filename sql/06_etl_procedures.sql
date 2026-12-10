/* =====================================================================
   06_etl_procedures.sql
   Procedures called by the SSIS package (ssis/ApplicantImport.dtsx).
   Flow: start batch -> bulk load file into stg -> validate -> upsert -> end batch
   ===================================================================== */
USE BenefitsSample;
GO

CREATE OR ALTER PROCEDURE audit.usp_EtlBatch_Start
    @PackageName NVARCHAR(100),
    @SourceFile  NVARCHAR(260),
    @BatchId     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO audit.EtlBatchLog (PackageName, SourceFile)
    VALUES (@PackageName, @SourceFile);
    SET @BatchId = SCOPE_IDENTITY();
END;
GO

/* Validate staged rows. Bad rows are logged and removed from the load. */
CREATE OR ALTER PROCEDURE stg.usp_ApplicantImport_Validate
    @BatchId INT
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH checks AS
    (
        SELECT
            s.RowId,
            s.CaseNumber,
            CASE
                WHEN NULLIF(LTRIM(RTRIM(s.CaseNumber)), N'') IS NULL       THEN N'Missing CaseNumber'
                WHEN LTRIM(RTRIM(s.CaseNumber)) NOT LIKE N'IA[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'
                                                                            THEN N'Invalid CaseNumber format'
                WHEN NULLIF(LTRIM(RTRIM(s.LastName)), N'') IS NULL         THEN N'Missing LastName'
                WHEN NULLIF(LTRIM(RTRIM(s.FirstName)), N'') IS NULL        THEN N'Missing FirstName'
                WHEN TRY_CONVERT(DATE, s.DateOfBirth, 101) IS NULL         THEN N'Invalid DateOfBirth (expected MM/DD/YYYY)'
                WHEN TRY_CONVERT(DATE, s.DateOfBirth, 101) > CAST(GETDATE() AS DATE)
                                                                            THEN N'DateOfBirth in the future'
                WHEN c.CountyId IS NULL                                     THEN N'Unknown county'
                WHEN NULLIF(LTRIM(RTRIM(s.Email)), N'') IS NOT NULL
                     AND LTRIM(RTRIM(s.Email)) NOT LIKE N'%_@_%._%'         THEN N'Invalid email'
            END AS ErrorReason
        FROM stg.ApplicantImport s
        LEFT JOIN dbo.County c ON c.CountyName = LTRIM(RTRIM(s.CountyName))
        WHERE s.BatchId = @BatchId
    ),
    -- Duplicate case numbers inside the same file: keep the last row, reject the rest
    dupes AS
    (
        SELECT RowId, CaseNumber,
               ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(CaseNumber)) ORDER BY RowId DESC) AS rn
        FROM stg.ApplicantImport
        WHERE BatchId = @BatchId
    )
    INSERT INTO stg.ApplicantImportError (BatchId, RowId, CaseNumber, ErrorReason)
    SELECT @BatchId, RowId, CaseNumber, ErrorReason FROM checks WHERE ErrorReason IS NOT NULL
    UNION ALL
    SELECT @BatchId, d.RowId, d.CaseNumber, N'Duplicate CaseNumber in file'
    FROM dupes d
    WHERE d.rn > 1
      AND NOT EXISTS (SELECT 1 FROM checks c WHERE c.RowId = d.RowId AND c.ErrorReason IS NOT NULL);

    DELETE s
    FROM stg.ApplicantImport s
    WHERE s.BatchId = @BatchId
      AND EXISTS (SELECT 1 FROM stg.ApplicantImportError e
                  WHERE e.BatchId = @BatchId AND e.RowId = s.RowId);

    SELECT COUNT(*) AS RejectedRows FROM stg.ApplicantImportError WHERE BatchId = @BatchId;
END;
GO

/* Upsert clean rows into dbo.Applicant (cleansing applied on the way in). */
CREATE OR ALTER PROCEDURE stg.usp_ApplicantImport_Merge
    @BatchId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Inserted INT = 0, @Updated INT = 0, @Read INT, @Rejected INT;

    SELECT @Read = COUNT(*) FROM stg.ApplicantImport WHERE BatchId = @BatchId;
    SELECT @Rejected = COUNT(*) FROM stg.ApplicantImportError WHERE BatchId = @BatchId;

    BEGIN TRY
        BEGIN TRANSACTION;

        ;WITH clean AS
        (
            SELECT
                LTRIM(RTRIM(s.CaseNumber))                                   AS CaseNumber,
                -- Proper-case names: "SMITH" / "smith" -> "Smith"
                UPPER(LEFT(LTRIM(RTRIM(s.FirstName)),1)) + LOWER(SUBSTRING(LTRIM(RTRIM(s.FirstName)),2,50)) AS FirstName,
                UPPER(LEFT(LTRIM(RTRIM(s.LastName)),1))  + LOWER(SUBSTRING(LTRIM(RTRIM(s.LastName)),2,50))  AS LastName,
                TRY_CONVERT(DATE, s.DateOfBirth, 101)                        AS DateOfBirth,
                c.CountyId,
                LOWER(NULLIF(LTRIM(RTRIM(s.Email)), N''))                    AS Email
            FROM stg.ApplicantImport s
            JOIN dbo.County c ON c.CountyName = LTRIM(RTRIM(s.CountyName))
            WHERE s.BatchId = @BatchId
        )
        UPDATE a
        SET a.FirstName   = cl.FirstName,
            a.LastName    = cl.LastName,
            a.DateOfBirth = cl.DateOfBirth,
            a.CountyId    = cl.CountyId,
            a.Email       = cl.Email
        FROM dbo.Applicant a
        JOIN clean cl ON cl.CaseNumber = a.CaseNumber
        -- only touch rows that actually changed (EXCEPT handles NULLs correctly)
        WHERE EXISTS (SELECT cl.FirstName, cl.LastName, cl.DateOfBirth, cl.CountyId, cl.Email
                      EXCEPT
                      SELECT a.FirstName, a.LastName, a.DateOfBirth, a.CountyId, a.Email);
        SET @Updated = @@ROWCOUNT;

        INSERT INTO dbo.Applicant (CaseNumber, FirstName, LastName, DateOfBirth, CountyId, Email)
        SELECT
            LTRIM(RTRIM(s.CaseNumber)),
            UPPER(LEFT(LTRIM(RTRIM(s.FirstName)),1)) + LOWER(SUBSTRING(LTRIM(RTRIM(s.FirstName)),2,50)),
            UPPER(LEFT(LTRIM(RTRIM(s.LastName)),1))  + LOWER(SUBSTRING(LTRIM(RTRIM(s.LastName)),2,50)),
            TRY_CONVERT(DATE, s.DateOfBirth, 101),
            c.CountyId,
            LOWER(NULLIF(LTRIM(RTRIM(s.Email)), N''))
        FROM stg.ApplicantImport s
        JOIN dbo.County c ON c.CountyName = LTRIM(RTRIM(s.CountyName))
        WHERE s.BatchId = @BatchId
          AND NOT EXISTS (SELECT 1 FROM dbo.Applicant a WHERE a.CaseNumber = LTRIM(RTRIM(s.CaseNumber)));
        SET @Inserted = @@ROWCOUNT;

        UPDATE audit.EtlBatchLog
        SET RowsRead = @Read + @Rejected, RowsInserted = @Inserted, RowsUpdated = @Updated,
            RowsRejected = @Rejected
        WHERE BatchId = @BatchId;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE audit.usp_EtlBatch_End
    @BatchId      INT,
    @Status       VARCHAR(10),          -- 'Succeeded' | 'Failed'
    @ErrorMessage NVARCHAR(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE audit.EtlBatchLog
    SET EndedAt = SYSUTCDATETIME(), Status = @Status, ErrorMessage = @ErrorMessage
    WHERE BatchId = @BatchId;

    -- Clean up staging for successful batches; keep failed batches for investigation
    IF @Status = 'Succeeded'
        DELETE FROM stg.ApplicantImport WHERE BatchId = @BatchId;
END;
GO
