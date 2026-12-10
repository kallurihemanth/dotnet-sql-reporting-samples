# .NET, SQL Server & Reporting Code Samples

**Hemanth Kalluri** – Senior .NET Full Stack Developer
[LinkedIn](https://www.linkedin.com/in/hemanth-kalluri/) · kallurihemanth.69@gmail.com

These samples show the kind of work I do day to day: SQL Server development and tuning, SSIS/SSRS, accessible front ends, and .NET APIs. They're built around a **fictional state benefits enrollment system** and use **synthetic data only**. No client code or data is included.

| Area | Folder | What it shows |
|---|---|---|
| SQL Server | [`sql/`](sql) | Schema design with constraints, set-based seed data, indexing strategy, report and API stored procedures, transactions with `TRY/CATCH` and audit trail, table-valued parameters, before/after performance tuning |
| SSIS | [`ssis/`](ssis) | Staging-based import with validation, error-row logging, upsert, batch logging and failure handling. Includes a test file with deliberate data problems. |
| SSRS | [`ssrs/`](ssrs) | Parameterized summary report: region drill-down, subtotals, grand totals, divide-by-zero-safe expressions, accessibility settings |
| Front end | [`frontend/`](frontend) | WCAG 2.1 AA form and data table in HTML5, Sass and vanilla JavaScript. Automated axe-core tests pass with 0 violations. |
| .NET API | [`api/`](api) | ASP.NET Core 8 minimal API with Dapper calling the stored procedures, validation, ProblemDetails errors, SQL error mapping, unit tests |
| CI/CD | [`azure-pipelines.yml`](azure-pipelines.yml), [`.github/workflows`](.github/workflows) | Build, unit tests, Sass compile, accessibility gate, SQL deploy smoke test |

---

## 1. SQL Server – `sql/`

Run in order in SSMS (SQL Server 2016+; written for 2019/2022):

| Script | Purpose |
|---|---|
| `01_schema.sql` | Tables with PK/FK/CHECK/UNIQUE constraints, staging and audit schemas |
| `02_seed_data.sql` | 50,000 applicants and about 150,000 enrollments, generated set-based (no loops) |
| `03_indexes.sql` | Covering, filtered and FK indexes, each tied to the query it supports |
| `04_stored_procedures.sql` | Report proc (CTEs, window functions), paged search (`OFFSET/FETCH`, `COUNT(*) OVER()`), transactional decision proc with locking and audit, batch close with a TVP |
| `05_performance_tuning.sql` | Five before/after examples: non-SARGable predicates, implicit conversion, cursor → set-based, key lookups, parameter sniffing |
| `06_etl_procedures.sql` | Validation, cleansing and upsert procs called by the SSIS package |
| `07_run_import_without_ssis.sql` | Runs the same ETL pipeline with `BULK INSERT` for testing without SSIS |

Measured results go in [`docs/tuning-results.md`](docs/tuning-results.md).

## 2. SSIS – `ssis/`

Control flow: **start batch log → load file to text staging → validate (bad rows → error table) → upsert changed/new rows → end batch log**, with an `OnError` handler that marks the batch as failed. See [`ssis/README.md`](ssis/README.md) for the design decisions, build steps and expected results with the sample file (13 rows: 4 inserted, 2 updated, 7 rejected with reasons).

## 3. SSRS – `ssrs/EnrollmentSummary.rdl`

- Parameters: date range, program (dropdown from a dataset, with an "All" option), region
- Region group rows with subtotals and drill-down to county and program detail
- Grand total row, header row repeated on each page, page X of Y footer
- Approval % uses a guarded `IIF`, because SSRS evaluates both branches and a plain `IIF` would still divide by zero

Open in **Report Builder** or Visual Studio (Reporting Services Projects). Update the data source to point to your server.

## 4. Accessible front end – `frontend/`

```bash
cd frontend
npm install
npx playwright install chromium
npm run build:css
npm run test:a11y
```

The page has an error summary that receives focus with links to each field, inline errors tied to fields with `aria-describedby`/`aria-invalid`, a grouped date-of-birth input, a polite live region for success, a captioned data table with header scopes, a skip link, a visible focus ring, reflow at 320px, and forced-colors and reduced-motion support.

The WCAG criteria mapping and the manual screen reader test log are in [`docs/accessibility.md`](docs/accessibility.md).

![Form with validation errors](docs/screenshots/form-error-state.png)

## 5. .NET 8 API – `api/`

```bash
cd api
dotnet test BenefitsApi.Tests          # unit tests
dotnet run --project BenefitsApi       # Swagger UI at https://localhost:7180/swagger
```

| Endpoint | Description |
|---|---|
| `GET /api/applicants?lastName=Sm&countyId=12&page=1&pageSize=25` | Paged search (calls `usp_Applicant_Search`) |
| `GET /api/applicants/{caseNumber}` | Applicant and enrollment history, one round trip with `QueryMultiple` |
| `POST /api/enrollments/{id}/decision` | Approve or deny. SQL `THROW` 50003/50004 maps to 404/409 |
| `POST /api/enrollments/close-batch` | Closes up to 500 enrollments in one call using a table-valued parameter |
| `GET /health` | Health check |

Design notes:

- Validation in the API and again in the stored procedures
- Every error comes back as RFC 7807 `application/problem+json`
- `CaseNumber` is sent as `VARCHAR` (`DbString.IsAnsi`) so SQL Server can use an index seek
- `CancellationToken` passed through to every query
- Connection string can switch to Managed Identity in Azure, with no stored password

## 6. CI/CD

- **Azure DevOps** (`azure-pipelines.yml`): .NET build, tests and publish artifact; Sass build plus the axe gate; deploys the SQL scripts to a disposable SQL Server 2022 container and runs the report proc
- **GitHub Actions** (`.github/workflows/ci.yml`): same API and accessibility checks on every push and PR
