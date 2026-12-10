/* =====================================================================
   03_indexes.sql
   Supporting indexes, designed from the queries in 04 and 05.
   Run this before 05_performance_tuning.sql.
   ===================================================================== */
USE BenefitsSample;
GO

-- Report + API search: filter on ProgramId/ApplicationDate, need Status/Benefit
-- without a key lookup back to the clustered index.
DROP INDEX IF EXISTS IX_Enrollment_Program_AppDate ON dbo.Enrollment;
CREATE NONCLUSTERED INDEX IX_Enrollment_Program_AppDate
    ON dbo.Enrollment (ProgramId, ApplicationDate)
    INCLUDE (ApplicantId, Status, DecisionDate, MonthlyBenefit);

-- Applicant history lookups (FK column - SQL Server does not index FKs automatically)
DROP INDEX IF EXISTS IX_Enrollment_ApplicantId ON dbo.Enrollment;
CREATE NONCLUSTERED INDEX IX_Enrollment_ApplicantId
    ON dbo.Enrollment (ApplicantId)
    INCLUDE (ProgramId, Status, ApplicationDate);

-- Pending work queue: filtered index stays small because only ~10% of rows qualify
DROP INDEX IF EXISTS IX_Enrollment_Pending ON dbo.Enrollment;
CREATE NONCLUSTERED INDEX IX_Enrollment_Pending
    ON dbo.Enrollment (ApplicationDate)
    INCLUDE (ApplicantId, ProgramId)
    WHERE Status = 'Pending';

-- Name search for caseworkers
DROP INDEX IF EXISTS IX_Applicant_LastName_FirstName ON dbo.Applicant;
CREATE NONCLUSTERED INDEX IX_Applicant_LastName_FirstName
    ON dbo.Applicant (LastName, FirstName)
    INCLUDE (CaseNumber, CountyId, DateOfBirth);

DROP INDEX IF EXISTS IX_Applicant_CountyId ON dbo.Applicant;
CREATE NONCLUSTERED INDEX IX_Applicant_CountyId ON dbo.Applicant (CountyId);
GO
