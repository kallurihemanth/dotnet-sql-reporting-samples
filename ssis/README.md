# SSIS – Applicant Import Package

Loads a legacy applicant extract (CSV) into SQL Server. Bad rows are redirected to an error table instead of failing the load, and every run is logged.

## Package flow (`ApplicantImport.dtsx`)

```
[SQL] Start batch log ── audit.usp_EtlBatch_Start  → User::BatchId
        │
[Data Flow] Load file to staging
        Flat File Source (applicants_*.csv)
          → Derived Column  (BatchId = @[User::BatchId])
          → OLE DB Destination  stg.ApplicantImport  (fast load)
        │
[SQL] Validate ── stg.usp_ApplicantImport_Validate @BatchId
        │            (bad rows → stg.ApplicantImportError, removed from staging)
[SQL] Upsert ──── stg.usp_ApplicantImport_Merge @BatchId
        │            (trim, proper-case, convert, update changed rows, insert new rows)
[SQL] End batch ─ audit.usp_EtlBatch_End @BatchId, 'Succeeded'
        │
[File System] Move file to \Archive

OnError event handler (package level):
        [SQL] audit.usp_EtlBatch_End @BatchId, 'Failed', @[System::ErrorDescription]
```

### Design decisions

| Decision | Why |
|---|---|
| Land everything as text in staging first | Legacy files have bad dates and formats. Text staging never fails on type conversion, so validation happens in SQL where it can be logged per row. |
| Validation and merge in stored procedures | Set-based T-SQL is faster than row-by-row Script Components and easier to unit-test and review. |
| Rejected rows logged, not fatal | One bad row shouldn't stop 50,000 good ones. The business gets an error list to fix at the source. |
| Update only changed rows (`EXCEPT` comparison) | Avoids needless writes and keeps `ModifiedDate` meaningful. |
| Batch log table | Shows rows read, inserted, updated and rejected for every run, so you can audit and troubleshoot without opening the package. |
| Project parameters for file path and connection string | Same package deploys to Dev/QA/Prod through SSIS catalog environments. No hard-coded values. |

## Build it (Visual Studio 2022 + SSIS Projects extension, ~20 minutes)

1. Run `sql/01_schema.sql` through `sql/06_etl_procedures.sql` against your local SQL Server.
2. New **Integration Services Project** → `ApplicantImportSSIS`. Rename `Package.dtsx` to `ApplicantImport.dtsx`.
3. **Project parameters:** `SourceFolder` (String, e.g. `C:\ETL\Inbound`) and `ConnString` (String).
4. **Connection managers:**
   - OLE DB → `BenefitsSample`. Set its `ConnectionString` expression to `$Project::ConnString`.
   - Flat File → point to `sample_data/applicants_2026_12.csv`, header row on, text qualifier `"`, all columns `DT_WSTR` (lengths: 50/100/100/30/100/300).
5. **Variables:** `User::BatchId` (Int32), `User::SourceFile` (String).
6. **Execute SQL Task "Start batch":**
   `EXEC audit.usp_EtlBatch_Start @PackageName = ?, @SourceFile = ?, @BatchId = ? OUTPUT;`
   Parameter mapping: `System::PackageName` (Input, 0), `User::SourceFile` (Input, 1), `User::BatchId` (Output, 2).
7. **Data Flow Task "Load staging":** Flat File Source → Derived Column `BatchId` = `@[User::BatchId]` → OLE DB Destination `stg.ApplicantImport` (Table or view – fast load, map columns, skip `RowId` and `LoadedAt`).
8. **Execute SQL Task "Validate":** `EXEC stg.usp_ApplicantImport_Validate @BatchId = ?;` (map `User::BatchId`).
9. **Execute SQL Task "Upsert":** `EXEC stg.usp_ApplicantImport_Merge @BatchId = ?;`
10. **Execute SQL Task "End batch":** `EXEC audit.usp_EtlBatch_End @BatchId = ?, @Status = 'Succeeded';`
11. **Event Handlers → OnError (package):** Execute SQL Task
    `EXEC audit.usp_EtlBatch_End @BatchId = ?, @Status = 'Failed', @ErrorMessage = ?;`
    Map `User::BatchId` and `System::ErrorDescription`.
12. Optional: wrap steps 6–11 in a **Foreach Loop** (File enumerator on `$Project::SourceFolder`, `applicants_*.csv`) mapped to `User::SourceFile`, and add a **File System Task** to move each file to `\Archive`.
13. Run it (F5), then take screenshots of the Control Flow and Data Flow for `docs/screenshots/`.

## Expected result with the sample file

The sample file has 13 rows, with problems added on purpose:

| Case | What's wrong | Result |
|---|---|---|
| IA0000060004 | County "Polk" not in reference table | Rejected – Unknown county |
| IA0000060005 | DOB `13/45/1988` | Rejected – Invalid DateOfBirth |
| IA0000060006 | Missing first name | Rejected – Missing FirstName |
| IA0000060007 | DOB in the future | Rejected – DateOfBirth in the future |
| IA0000060008 | Email without `@` | Rejected – Invalid email |
| IA00000600X9 | Letter inside case number | Rejected – Invalid CaseNumber format |
| IA0000060010 (1st row) | Same case twice in the file | Rejected – Duplicate (last row wins) |
| IA0000060001–03, 060010 | Valid (names/spaces/case cleaned up) | **4 inserted** |
| IA0000000001–02 | Existing applicants with changes | **2 updated** |

Check the results:

```sql
SELECT * FROM audit.EtlBatchLog ORDER BY BatchId DESC;
SELECT * FROM stg.ApplicantImportError ORDER BY ErrorId DESC;
SELECT * FROM dbo.Applicant WHERE CaseNumber LIKE 'IA000006%';
```

## No SSIS installed?

`sql/07_run_import_without_ssis.sql` runs the same pipeline with `BULK INSERT`, so you can test the procedures from SSMS alone.
