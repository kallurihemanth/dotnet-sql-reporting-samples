/* =====================================================================
   02_seed_data.sql
   Generates synthetic data set-based (no loops/cursors):
     - 20 counties, 5 programs
     - 50,000 applicants
     - ~150,000 enrollments
   Large enough to see real differences in execution plans.
   ===================================================================== */
USE BenefitsSample;
GO
SET NOCOUNT ON;

INSERT INTO dbo.County (CountyId, CountyName, Region)
SELECT v.Id, v.Name, v.Region
FROM (VALUES
    (1,N'Adair',N'Central'),(2,N'Benton',N'East'),(3,N'Clay',N'North'),(4,N'Dallas',N'Central'),
    (5,N'Emmet',N'North'),(6,N'Fayette',N'East'),(7,N'Grundy',N'Central'),(8,N'Harrison',N'West'),
    (9,N'Ida',N'West'),(10,N'Jasper',N'Central'),(11,N'Keokuk',N'South'),(12,N'Linn',N'East'),
    (13,N'Madison',N'Central'),(14,N'Nora',N'South'),(15,N'Osceola',N'North'),(16,N'Page',N'South'),
    (17,N'Ringgold',N'South'),(18,N'Story',N'Central'),(19,N'Taylor',N'South'),(20,N'Union',N'South')
) v(Id, Name, Region);

INSERT INTO dbo.Program (ProgramId, ProgramCode, ProgramName)
VALUES (1,'FOOD',N'Food Assistance'),
       (2,'CHILD',N'Child Care Assistance'),
       (3,'ENERGY',N'Home Energy Assistance'),
       (4,'HOUSE',N'Housing Support'),
       (5,'MED',N'Medical Assistance');

/* Number generator: 50,000 rows */
;WITH n AS
(
    SELECT TOP (50000) CAST(ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS INT) AS N   -- INT: DATEADD rejects BIGINT
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO dbo.Applicant (CaseNumber, FirstName, LastName, DateOfBirth, CountyId, Email)
SELECT
    'IA' + RIGHT('0000000000' + CAST(N AS VARCHAR(10)), 10),
    CHOOSE(N % 10 + 1, N'Alex',N'Jordan',N'Taylor',N'Morgan',N'Casey',N'Riley',N'Jamie',N'Avery',N'Quinn',N'Drew'),
    CHOOSE(N % 12 + 1, N'Smith',N'Johnson',N'Brown',N'Miller',N'Davis',N'Wilson',N'Moore',N'Clark',N'Hall',N'Young',N'King',N'Lee'),
    DATEADD(DAY, -(N % 25000) - 6570, CAST('2026-01-01' AS DATE)),   -- ages ~18-86
    N % 20 + 1,
    CASE WHEN N % 7 = 0 THEN NULL ELSE CONCAT(N'applicant', N, N'@example.org') END
FROM n;

/* ~3 enrollments per applicant across programs and years */
;WITH x AS
(
    SELECT a.ApplicantId, p.ProgramId,
           -- deterministic pseudo-random value (NEWID() can be re-evaluated per reference)
           ABS(CHECKSUM(HASHBYTES('MD5', CONCAT(a.ApplicantId, '-', p.ProgramId)))) % 1000 AS R
    FROM dbo.Applicant a
    CROSS JOIN dbo.Program p
)
INSERT INTO dbo.Enrollment (ApplicantId, ProgramId, Status, ApplicationDate, DecisionDate, MonthlyBenefit)
SELECT
    ApplicantId,
    ProgramId,
    s.Status,
    d.ApplicationDate,
    CASE WHEN s.Status = 'Pending' THEN NULL ELSE DATEADD(DAY, R % 45 + 1, d.ApplicationDate) END,
    CASE WHEN s.Status IN ('Approved','Closed') THEN CAST(50 + (R % 900) AS DECIMAL(10,2)) END
FROM x
CROSS APPLY (SELECT DATEADD(DAY, -(R * 7 % 1460), CAST('2026-11-30' AS DATE)) AS ApplicationDate) d
CROSS APPLY (SELECT CASE WHEN R % 10 < 5 THEN 'Approved'
                         WHEN R % 10 < 7 THEN 'Denied'
                         WHEN R % 10 < 8 THEN 'Pending'
                         ELSE 'Closed' END AS Status) s
WHERE R < 600;   -- ~60% of applicant/program pairs get an enrollment

PRINT CONCAT('Applicants: ', (SELECT COUNT(*) FROM dbo.Applicant),
             ' | Enrollments: ', (SELECT COUNT(*) FROM dbo.Enrollment));
GO
