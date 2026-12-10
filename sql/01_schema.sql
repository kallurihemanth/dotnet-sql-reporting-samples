/* =====================================================================
   01_schema.sql
   Sample schema for a fictional state benefits enrollment system.
   All data in this repository is synthetic - no real client data.
   Target: SQL Server 2016+ (tested patterns for 2019/2022)
   ===================================================================== */

IF DB_ID(N'BenefitsSample') IS NULL
    CREATE DATABASE BenefitsSample;
GO

USE BenefitsSample;
GO

IF SCHEMA_ID(N'stg') IS NULL EXEC (N'CREATE SCHEMA stg AUTHORIZATION dbo;');
IF SCHEMA_ID(N'audit') IS NULL EXEC (N'CREATE SCHEMA audit AUTHORIZATION dbo;');
GO

/* ---------- Reference tables ---------- */
DROP TABLE IF EXISTS dbo.Enrollment;
DROP TABLE IF EXISTS dbo.Applicant;
DROP TABLE IF EXISTS dbo.Program;
DROP TABLE IF EXISTS dbo.County;
GO

CREATE TABLE dbo.County
(
    CountyId    INT           NOT NULL CONSTRAINT PK_County PRIMARY KEY,
    CountyName  NVARCHAR(50)  NOT NULL,
    Region      NVARCHAR(20)  NOT NULL
);

CREATE TABLE dbo.Program
(
    ProgramId    INT           NOT NULL CONSTRAINT PK_Program PRIMARY KEY,
    ProgramCode  VARCHAR(10)   NOT NULL CONSTRAINT UQ_Program_Code UNIQUE,
    ProgramName  NVARCHAR(100) NOT NULL,
    IsActive     BIT           NOT NULL CONSTRAINT DF_Program_IsActive DEFAULT (1)
);

/* ---------- Core tables ---------- */
CREATE TABLE dbo.Applicant
(
    ApplicantId    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Applicant PRIMARY KEY,
    CaseNumber     VARCHAR(12)   NOT NULL CONSTRAINT UQ_Applicant_CaseNumber UNIQUE,
    FirstName      NVARCHAR(50)  NOT NULL,
    LastName       NVARCHAR(50)  NOT NULL,
    DateOfBirth    DATE          NOT NULL,
    CountyId       INT           NOT NULL CONSTRAINT FK_Applicant_County REFERENCES dbo.County (CountyId),
    Email          NVARCHAR(254) NULL,
    CreatedDate    DATETIME2(0)  NOT NULL CONSTRAINT DF_Applicant_Created DEFAULT (SYSUTCDATETIME())
);

CREATE TABLE dbo.Enrollment
(
    EnrollmentId    BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Enrollment PRIMARY KEY,
    ApplicantId     INT           NOT NULL CONSTRAINT FK_Enrollment_Applicant REFERENCES dbo.Applicant (ApplicantId),
    ProgramId       INT           NOT NULL CONSTRAINT FK_Enrollment_Program   REFERENCES dbo.Program (ProgramId),
    Status          VARCHAR(10)   NOT NULL
        CONSTRAINT CK_Enrollment_Status CHECK (Status IN ('Pending','Approved','Denied','Closed')),
    ApplicationDate DATE          NOT NULL,
    DecisionDate    DATE          NULL,
    MonthlyBenefit  DECIMAL(10,2) NULL CONSTRAINT CK_Enrollment_Benefit CHECK (MonthlyBenefit >= 0),
    ModifiedDate    DATETIME2(0)  NOT NULL CONSTRAINT DF_Enrollment_Modified DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_Enrollment_Dates CHECK (DecisionDate IS NULL OR DecisionDate >= ApplicationDate)
);
GO

/* ---------- Staging + error tables (used by the SSIS package) ---------- */
DROP TABLE IF EXISTS stg.ApplicantImport;
DROP TABLE IF EXISTS stg.ApplicantImportError;
GO

-- Raw landing table: everything as text, exactly as received from the legacy file
CREATE TABLE stg.ApplicantImport
(
    RowId        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_ApplicantImport PRIMARY KEY,
    BatchId      INT            NOT NULL,
    CaseNumber   NVARCHAR(50)   NULL,
    FirstName    NVARCHAR(100)  NULL,
    LastName     NVARCHAR(100)  NULL,
    DateOfBirth  NVARCHAR(30)   NULL,
    CountyName   NVARCHAR(100)  NULL,
    Email        NVARCHAR(300)  NULL,
    LoadedAt     DATETIME2(0)   NOT NULL CONSTRAINT DF_stg_LoadedAt DEFAULT (SYSUTCDATETIME())
);

CREATE TABLE stg.ApplicantImportError
(
    ErrorId      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_stg_ApplicantImportError PRIMARY KEY,
    BatchId      INT            NOT NULL,
    RowId        INT            NOT NULL,
    CaseNumber   NVARCHAR(50)   NULL,
    ErrorReason  NVARCHAR(200)  NOT NULL,
    LoggedAt     DATETIME2(0)   NOT NULL CONSTRAINT DF_stg_Err_LoggedAt DEFAULT (SYSUTCDATETIME())
);

/* ---------- ETL batch log ---------- */
DROP TABLE IF EXISTS audit.EtlBatchLog;
GO
CREATE TABLE audit.EtlBatchLog
(
    BatchId       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EtlBatchLog PRIMARY KEY,
    PackageName   NVARCHAR(100) NOT NULL,
    SourceFile    NVARCHAR(260) NULL,
    StartedAt     DATETIME2(0)  NOT NULL CONSTRAINT DF_EtlBatch_Started DEFAULT (SYSUTCDATETIME()),
    EndedAt       DATETIME2(0)  NULL,
    RowsRead      INT           NULL,
    RowsInserted  INT           NULL,
    RowsUpdated   INT           NULL,
    RowsRejected  INT           NULL,
    Status        VARCHAR(10)   NOT NULL CONSTRAINT DF_EtlBatch_Status DEFAULT ('Running'),
    ErrorMessage  NVARCHAR(4000) NULL
);
GO
