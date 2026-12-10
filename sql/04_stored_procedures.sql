/* =====================================================================
   04_stored_procedures.sql
   Procedures used by the SSRS report and the .NET API.
   Patterns shown: CTEs, window functions, set-based logic, parameter
   validation, TRY/CATCH with transactions, OFFSET/FETCH paging, and
   table-valued parameters.
   ===================================================================== */
USE BenefitsSample;
GO

/* ---------------------------------------------------------------------
   1) Report procedure: monthly enrollment summary by county and program
      Used by ssrs/EnrollmentSummary.rdl
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_Report_EnrollmentSummary
    @StartDate  DATE,
    @EndDate    DATE,
    @ProgramId  INT = NULL,          -- NULL = all programs
    @Region     NVARCHAR(20) = NULL  -- NULL = all regions
AS
BEGIN
    SET NOCOUNT ON;

    IF @StartDate IS NULL OR @EndDate IS NULL OR @EndDate < @StartDate
    BEGIN
        RAISERROR (N'A valid date range is required (EndDate must be on or after StartDate).', 16, 1);
        RETURN;
    END;

    -- Half-open range keeps the predicate SARGable and includes the whole end day
    DECLARE @EndExclusive DATE = DATEADD(DAY, 1, @EndDate);

    ;WITH base AS
    (
        SELECT
            c.Region,
            c.CountyName,
            p.ProgramName,
            e.Status,
            e.MonthlyBenefit,
            DATEDIFF(DAY, e.ApplicationDate, e.DecisionDate) AS DaysToDecision
        FROM dbo.Enrollment e
        JOIN dbo.Applicant  a ON a.ApplicantId = e.ApplicantId
        JOIN dbo.County     c ON c.CountyId    = a.CountyId
        JOIN dbo.Program    p ON p.ProgramId   = e.ProgramId
        WHERE e.ApplicationDate >= @StartDate
          AND e.ApplicationDate <  @EndExclusive
          AND (@ProgramId IS NULL OR e.ProgramId = @ProgramId)
          AND (@Region    IS NULL OR c.Region    = @Region)
    ),
    agg AS
    (
        SELECT
            Region,
            CountyName,
            ProgramName,
            COUNT(*)                                              AS Applications,
            SUM(CASE WHEN Status = 'Approved' THEN 1 ELSE 0 END)  AS Approved,
            SUM(CASE WHEN Status = 'Denied'   THEN 1 ELSE 0 END)  AS Denied,
            SUM(CASE WHEN Status = 'Pending'  THEN 1 ELSE 0 END)  AS Pending,
            SUM(CASE WHEN Status = 'Approved' THEN MonthlyBenefit ELSE 0 END) AS ApprovedMonthlyBenefit,
            AVG(CAST(DaysToDecision AS DECIMAL(9,2)))             AS AvgDaysToDecision
        FROM base
        GROUP BY Region, CountyName, ProgramName
    )
    SELECT
        Region,
        CountyName,
        ProgramName,
        Applications,
        Approved,
        Denied,
        Pending,
        CAST(100.0 * Approved / NULLIF(Approved + Denied, 0) AS DECIMAL(5,1)) AS ApprovalRatePct,
        ApprovedMonthlyBenefit,
        AvgDaysToDecision,
        -- Rank counties inside each region by volume (window function)
        DENSE_RANK() OVER (PARTITION BY Region, ProgramName ORDER BY Applications DESC) AS VolumeRankInRegion
    FROM agg
    ORDER BY Region, CountyName, ProgramName
    OPTION (RECOMPILE);  -- optional parameters: compile a plan for the actual values
END;
GO

/* ---------------------------------------------------------------------
   2) API search procedure with paging and total row count
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_Applicant_Search
    @LastName   NVARCHAR(50) = NULL,
    @CountyId   INT          = NULL,
    @PageNumber INT          = 1,
    @PageSize   INT          = 25
AS
BEGIN
    SET NOCOUNT ON;

    SET @PageNumber = CASE WHEN @PageNumber < 1 THEN 1 ELSE @PageNumber END;
    SET @PageSize   = CASE WHEN @PageSize < 1 THEN 25 WHEN @PageSize > 100 THEN 100 ELSE @PageSize END;

    SELECT
        a.ApplicantId,
        a.CaseNumber,
        a.FirstName,
        a.LastName,
        a.DateOfBirth,
        c.CountyName,
        ec.ActiveEnrollments,
        COUNT(*) OVER () AS TotalRows
    FROM dbo.Applicant a
    JOIN dbo.County c ON c.CountyId = a.CountyId
    OUTER APPLY
    (
        SELECT COUNT(*) AS ActiveEnrollments
        FROM dbo.Enrollment e
        WHERE e.ApplicantId = a.ApplicantId
          AND e.Status IN ('Approved','Pending')
    ) ec
    WHERE (@LastName IS NULL OR a.LastName LIKE @LastName + N'%')   -- prefix search stays SARGable
      AND (@CountyId IS NULL OR a.CountyId = @CountyId)
    ORDER BY a.LastName, a.FirstName, a.ApplicantId
    OFFSET (@PageNumber - 1) * @PageSize ROWS
    FETCH NEXT @PageSize ROWS ONLY
    OPTION (RECOMPILE);
END;
GO

/* ---------------------------------------------------------------------
   3) Transactional update with validation, TRY/CATCH and audit
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS audit.EnrollmentStatusHistory;
GO
CREATE TABLE audit.EnrollmentStatusHistory
(
    HistoryId     BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EnrollmentStatusHistory PRIMARY KEY,
    EnrollmentId  BIGINT        NOT NULL,
    OldStatus     VARCHAR(10)   NOT NULL,
    NewStatus     VARCHAR(10)   NOT NULL,
    ChangedBy     NVARCHAR(128) NOT NULL,
    ChangedAt     DATETIME2(0)  NOT NULL CONSTRAINT DF_EnrollmentStatusHistory_ChangedAt DEFAULT (SYSUTCDATETIME())
);
GO

CREATE OR ALTER PROCEDURE dbo.usp_Enrollment_Decide
    @EnrollmentId   BIGINT,
    @NewStatus      VARCHAR(10),
    @MonthlyBenefit DECIMAL(10,2) = NULL,
    @ChangedBy      NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- any runtime error rolls back the whole transaction

    IF @NewStatus NOT IN ('Approved','Denied')
        THROW 50001, N'NewStatus must be Approved or Denied.', 1;

    IF @NewStatus = 'Approved' AND (@MonthlyBenefit IS NULL OR @MonthlyBenefit <= 0)
        THROW 50002, N'An approved enrollment requires a positive MonthlyBenefit.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @OldStatus VARCHAR(10);

        -- UPDLOCK/HOLDLOCK: two caseworkers deciding the same case cannot both win
        SELECT @OldStatus = Status
        FROM dbo.Enrollment WITH (UPDLOCK, HOLDLOCK)
        WHERE EnrollmentId = @EnrollmentId;

        IF @OldStatus IS NULL
            THROW 50003, N'Enrollment not found.', 1;

        IF @OldStatus <> 'Pending'
            THROW 50004, N'Only Pending enrollments can be decided.', 1;

        UPDATE dbo.Enrollment
        SET Status         = @NewStatus,
            DecisionDate   = CAST(SYSUTCDATETIME() AS DATE),
            MonthlyBenefit = CASE WHEN @NewStatus = 'Approved' THEN @MonthlyBenefit END,
            ModifiedDate   = SYSUTCDATETIME()
        WHERE EnrollmentId = @EnrollmentId;

        INSERT INTO audit.EnrollmentStatusHistory (EnrollmentId, OldStatus, NewStatus, ChangedBy)
        VALUES (@EnrollmentId, @OldStatus, @NewStatus, @ChangedBy);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;   -- re-raise the original error to the caller (API maps it to a 4xx/5xx)
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   4) Bulk status close using a table-valued parameter
      (one round trip from .NET instead of N calls)
   --------------------------------------------------------------------- */
IF TYPE_ID(N'dbo.EnrollmentIdList') IS NULL
    CREATE TYPE dbo.EnrollmentIdList AS TABLE (EnrollmentId BIGINT NOT NULL PRIMARY KEY);
GO

CREATE OR ALTER PROCEDURE dbo.usp_Enrollment_CloseBatch
    @Ids       dbo.EnrollmentIdList READONLY,
    @ChangedBy NVARCHAR(128)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @changes TABLE (EnrollmentId BIGINT, OldStatus VARCHAR(10));

        UPDATE e
        SET e.Status = 'Closed',
            e.ModifiedDate = SYSUTCDATETIME()
        OUTPUT deleted.EnrollmentId, deleted.Status INTO @changes (EnrollmentId, OldStatus)
        FROM dbo.Enrollment e
        JOIN @Ids i ON i.EnrollmentId = e.EnrollmentId
        WHERE e.Status = 'Approved';

        INSERT INTO audit.EnrollmentStatusHistory (EnrollmentId, OldStatus, NewStatus, ChangedBy)
        SELECT EnrollmentId, OldStatus, 'Closed', @ChangedBy
        FROM @changes;

        COMMIT TRANSACTION;

        SELECT COUNT(*) AS ClosedCount FROM @changes;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
