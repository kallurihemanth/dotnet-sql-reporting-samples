# Performance tuning results

Results from running `sql/05_performance_tuning.sql` against the seeded data (50,000 applicants, about 150,000 enrollments).

How to measure: in SSMS, turn on **Include Actual Execution Plan** (Ctrl+M) and run with `SET STATISTICS IO, TIME ON`. Copy logical reads and elapsed time from the Messages tab. Clear the cache between runs on a dev box only (`DBCC DROPCLEANBUFFERS`).

| # | Problem | Fix | Plan before → after | Logical reads before → after | Elapsed ms before → after |
|---|---|---|---|---|---|
| 1 | `YEAR()`/`MONTH()` on the filtered column (non-SARGable) | Half-open date range on the bare column | Scan → Seek | | |
| 2 | NVARCHAR parameter vs VARCHAR column (implicit conversion) | Matching data type; `DbString { IsAnsi = true }` in Dapper | Scan + CONVERT_IMPLICIT warning → Seek | | |
| 3 | Cursor, one query per applicant | `ROW_NUMBER()` set-based query | 2,000 executions → 1 | | |
| 4 | Key lookup for every row | `INCLUDE` columns on `IX_Enrollment_ApplicantId` | Seek + Key Lookup → Seek only | | |
| 5 | Catch-all optional parameters (parameter sniffing) | `OPTION (RECOMPILE)` for report procs; parameterized `sp_executesql` for high-frequency procs | One cached plan for every case → plan per parameter shape | | |

Save plan screenshots to `docs/screenshots/` (for example `tuning-1-before.png`, `tuning-1-after.png`).
