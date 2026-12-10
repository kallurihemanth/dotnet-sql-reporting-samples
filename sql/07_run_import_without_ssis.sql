/* =====================================================================
   07_run_import_without_ssis.sql
   Runs the same pipeline as ssis/ApplicantImport.dtsx using BULK INSERT,
   so the ETL procedures can be tested from SSMS without SSIS.
   Change @File to the full path of ssis/sample_data/applicants_2026_12.csv
   (the path must be readable by the SQL Server service account).
   ===================================================================== */
USE BenefitsSample;
GO
SET NOCOUNT ON;

DECLARE @File    NVARCHAR(260) = N'C:\ETL\Inbound\applicants_2026_12.csv';
DECLARE @BatchId INT;

EXEC audit.usp_EtlBatch_Start
     @PackageName = N'ApplicantImport (T-SQL runner)',
     @SourceFile  = @File,
     @BatchId     = @BatchId OUTPUT;

BEGIN TRY
    -- Land the file as text (same as the SSIS Data Flow)
    DROP TABLE IF EXISTS #raw;
    CREATE TABLE #raw
    (
        CaseNumber NVARCHAR(50), FirstName NVARCHAR(100), LastName NVARCHAR(100),
        DateOfBirth NVARCHAR(30), CountyName NVARCHAR(100), Email NVARCHAR(300)
    );

    -- BULK INSERT does not accept a variable for the file name, so build it safely (escape quotes)
    DECLARE @sql NVARCHAR(MAX) = N'
        BULK INSERT #raw FROM N''' + REPLACE(@File, N'''', N'''''') + N'''
        WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'');';
    EXEC sys.sp_executesql @sql;

    INSERT INTO stg.ApplicantImport (BatchId, CaseNumber, FirstName, LastName, DateOfBirth, CountyName, Email)
    SELECT @BatchId, CaseNumber, FirstName, LastName, DateOfBirth, CountyName, NULLIF(Email, N'')
    FROM #raw;

    EXEC stg.usp_ApplicantImport_Validate @BatchId = @BatchId;
    EXEC stg.usp_ApplicantImport_Merge    @BatchId = @BatchId;
    EXEC audit.usp_EtlBatch_End           @BatchId = @BatchId, @Status = 'Succeeded';
END TRY
BEGIN CATCH
    DECLARE @msg NVARCHAR(4000) = ERROR_MESSAGE();
    EXEC audit.usp_EtlBatch_End @BatchId = @BatchId, @Status = 'Failed', @ErrorMessage = @msg;
    THROW;
END CATCH;

SELECT * FROM audit.EtlBatchLog WHERE BatchId = @BatchId;
SELECT ErrorReason, CaseNumber FROM stg.ApplicantImportError WHERE BatchId = @BatchId ORDER BY RowId;
GO
