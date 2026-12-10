/* =====================================================================
   05_performance_tuning.sql
   Before/after tuning examples. Run each pair with:
       SET STATISTICS IO, TIME ON;
   and "Include Actual Execution Plan" (Ctrl+M) in SSMS.
   Record your own logical reads / elapsed time in docs/tuning-results.md.

   Run 03_indexes.sql first. Each BEFORE/AFTER pair runs against the
   same indexes, so the difference comes only from how the query is written
   (except Example 4, which explains the INCLUDE columns on the index).
   ===================================================================== */
USE BenefitsSample;
GO
SET STATISTICS IO, TIME ON;
GO

/* =====================================================================
   Example 1 - Non-SARGable date predicate
   Problem: wrapping the column in a function (YEAR/MONTH) stops SQL Server
   from seeking on an index - every row is scanned and evaluated.
   ===================================================================== */

-- BEFORE: function on the column -> Index/Clustered Index SCAN
SELECT COUNT(*) AS Apps, SUM(MonthlyBenefit) AS Benefit
FROM dbo.Enrollment
WHERE ProgramId = 1
  AND YEAR(ApplicationDate) = 2025
  AND MONTH(ApplicationDate) = 6;

-- AFTER: half-open range on the bare column -> Index SEEK on IX_Enrollment_Program_AppDate
SELECT COUNT(*) AS Apps, SUM(MonthlyBenefit) AS Benefit
FROM dbo.Enrollment
WHERE ProgramId = 1
  AND ApplicationDate >= '2025-06-01'
  AND ApplicationDate <  '2025-07-01';
GO

/* =====================================================================
   Example 2 - Implicit conversion
   Problem: CaseNumber is VARCHAR. Comparing it to an NVARCHAR parameter
   converts the COLUMN (data type precedence), which turns a seek into a scan.
   Very common when .NET passes strings as NVARCHAR by default.
   ===================================================================== */

-- BEFORE: N'' literal -> CONVERT_IMPLICIT warning in the plan
DECLARE @CaseN NVARCHAR(12) = N'IA0000012345';
SELECT ApplicantId, FirstName, LastName
FROM dbo.Applicant
WHERE CaseNumber = @CaseN;

-- AFTER: matching data type -> clean seek on UQ_Applicant_CaseNumber
DECLARE @Case VARCHAR(12) = 'IA0000012345';
SELECT ApplicantId, FirstName, LastName
FROM dbo.Applicant
WHERE CaseNumber = @Case;
-- .NET fix: in Dapper use new DbString { Value = x, IsAnsi = true, Length = 12 }
GO

/* =====================================================================
   Example 3 - Row-by-row (RBAR) logic replaced with set-based SQL
   Problem: a cursor that calculates each applicant's latest enrollment
   does one query per row.
   ===================================================================== */

-- BEFORE: cursor (shown for comparison - limited to 2,000 rows so it finishes)
DECLARE @Latest TABLE (ApplicantId INT, ProgramId INT, ApplicationDate DATE);
DECLARE @Id INT;
DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT TOP (2000) ApplicantId FROM dbo.Applicant ORDER BY ApplicantId;
OPEN cur;
FETCH NEXT FROM cur INTO @Id;
WHILE @@FETCH_STATUS = 0
BEGIN
    INSERT INTO @Latest
    SELECT TOP (1) ApplicantId, ProgramId, ApplicationDate
    FROM dbo.Enrollment
    WHERE ApplicantId = @Id
    ORDER BY ApplicationDate DESC;
    FETCH NEXT FROM cur INTO @Id;
END;
CLOSE cur; DEALLOCATE cur;

-- AFTER: one set-based statement for ALL 50,000 applicants
;WITH ranked AS
(
    SELECT ApplicantId, ProgramId, ApplicationDate,
           ROW_NUMBER() OVER (PARTITION BY ApplicantId ORDER BY ApplicationDate DESC) AS rn
    FROM dbo.Enrollment
)
SELECT ApplicantId, ProgramId, ApplicationDate
FROM ranked
WHERE rn = 1;
GO

/* =====================================================================
   Example 4 - Key lookups
   Problem: an index on ApplicantId alone forces a Key Lookup for every
   row to fetch Status/ApplicationDate. Fix: INCLUDE columns
   (see IX_Enrollment_ApplicantId in 03_indexes.sql).
   ===================================================================== */
SELECT e.ProgramId, e.Status, e.ApplicationDate
FROM dbo.Enrollment e
WHERE e.ApplicantId = 4242;
GO

/* =====================================================================
   Example 5 - Parameter sniffing with "catch-all" optional parameters
   Problem: WHERE (@p IS NULL OR col = @p) caches one plan for the first
   set of values, which can be terrible for later calls.
   Fixes shown in 04_stored_procedures.sql: OPTION (RECOMPILE) for
   low-frequency report procs. For high-frequency procs, dynamic SQL with
   sp_executesql (below) gives a reusable plan per parameter shape.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_Enrollment_Find_Dynamic
    @ProgramId INT  = NULL,
    @Status    VARCHAR(10) = NULL,
    @FromDate  DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @sql NVARCHAR(MAX) = N'
        SELECT TOP (500) EnrollmentId, ApplicantId, ProgramId, Status, ApplicationDate
        FROM dbo.Enrollment
        WHERE 1 = 1';

    IF @ProgramId IS NOT NULL SET @sql += N' AND ProgramId = @ProgramId';
    IF @Status    IS NOT NULL SET @sql += N' AND Status = @Status';
    IF @FromDate  IS NOT NULL SET @sql += N' AND ApplicationDate >= @FromDate';
    SET @sql += N' ORDER BY ApplicationDate DESC;';

    -- Fully parameterized: no string concatenation of values, so no SQL injection
    EXEC sys.sp_executesql
        @sql,
        N'@ProgramId INT, @Status VARCHAR(10), @FromDate DATE',
        @ProgramId = @ProgramId, @Status = @Status, @FromDate = @FromDate;
END;
GO

SET STATISTICS IO, TIME OFF;
GO
