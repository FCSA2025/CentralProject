# acctw — local accounting warehouse

SQL-only warehouse beside classic `web`/`acct` tables. No C# changes.

| Target | Value |
|--------|--------|
| Database | **`micsprod`** (remicsdev and production) |
| Engine | **SQL Server 2014** (DROP+CREATE procs/views; no `CREATE OR ALTER`) |
| Apply | `sqlcmd -I -d micsprod` (QUOTED_IDENTIFIER ON) |

## Where disk / filestorage comes from

`acctw` does **not** scan the filesystem itself. Nightly copies from SQL:

`acct.fileStorage_temp` → `acctw.disk_file_fact` / `disk_storage_daily`

That temp table is filled by classic **DailyStorage.exe**, which walks:

**`{WebDrive}\Inetpub\{SiteType}\mics\userdirs`**

| Host | Example path |
|------|----------------|
| remicsdev | `D:\Inetpub\remicsdev\mics\userdirs` |
| production | `D:\Inetpub\mics\mics\userdirs` (`-SiteType mics`) |

**Drive-mapping risk:** userdirs live on the **IIS** host. SQL Agent on the SQL host may not see that drive. `acctw` only reads `fileStorage_temp`; DailyStorage must run where `webdrive` is mapped. Preflight: `07_userdirs_inventory_test.ps1` on the IIS box.

(operator folders under that, e.g. `...\userdirs\rctl\rctl11\...`).  
Separately, the Excel reconstruction used a **copy** under  
`docs/remicsdev/accounting-source-data/UseDirsFromProd\Files` — that is **not** the live acctw path.

## Scripts (apply order)

1. `01_ddl.sql` — schema + 10 tables + harvest_state  
2. `02_harvest.sql` — `acctw.HarvestDailyUsage`  
3. `03_nightly.sql` — `acctw.NightlySnapshots @as_of_date`  
3b. `03b_nightly_fees_db.sql` — `acctw.NightlyFeesDb` (insert-only fees/DB; does not change NightlySnapshots)  
3c. `03c_backfill_fees_db.sql` — one-shot loop Oct 3 through latest classic fee/DB dates  
4. `04_month_close.sql` — `acctw.MonthClose` + views  

**Next pickup:** [ACCTW-NOVEMBER-MONTH-CLOSE.md](../ACCTW-NOVEMBER-MONTH-CLOSE.md) — 1 Nov 2026 October month-close test (do not re-run smoke on prod). Job and classic-billing findings, 3 Nov 2026: [ACCTW-JOBS-AND-CLASSIC-2026-11-03.md](../ACCTW-JOBS-AND-CLASSIC-2026-11-03.md).  
5. `05_smoke_test.sql` — harvest + nightly + month-close checks  
6. `06_sql_agent_jobs.sql` — schedules (does not touch classic DailyBilling)  
7. `07_userdirs_inventory_test.ps1` — IIS-side path + optional `fileStorage_temp` compare  

### Production cutover (copy of remicsdev — classic jobs stay on)

1. On SQL 2014 / `micsprod`: apply `01`→`04` with `sqlcmd -I -d micsprod`.  
2. Let harvest run (or run smoke `05` once `web.daily_usage` has rows).  
3. Apply `06` Agent jobs.  
4. On **IIS / DailyStorage host**: run `07` with prod `-WebDrive` / `-SiteType mics` (optional `-SqlServer`).  
5. Dual-run beside classic until a month of matching numbers.

Remicsdev already has schema, procs, and Agent jobs; re-apply `02`–`04` after SQL2014 rewrites so local matches prod-ready scripts.

```powershell
# remicsdev (example)
sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -d micsprod -I -i 01_ddl.sql
sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -d micsprod -I -i 02_harvest.sql
sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -d micsprod -I -i 03_nightly.sql
sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -d micsprod -I -i 04_month_close.sql

# IIS preflight — remicsdev
.\07_userdirs_inventory_test.ps1 -WebDrive D: -SiteType remicsdev `
  -SqlServer "EC2AMAZ-9DKDM82\REMICS_DEV"

# IIS preflight — production
.\07_userdirs_inventory_test.ps1 -WebDrive D: -SiteType mics -SqlServer "<prod-sql>"
```

## Schedule (SQL Agent — enabled on remicsdev)

| Job | Frequency | Proc |
|-----|-----------|------|
| `acctw_HarvestDailyUsage` | every 30 min | `EXEC acctw.HarvestDailyUsage` |
| `acctw_NightlySnapshots` | daily 01:30 | harvest then `NightlySnapshots` (yesterday) |
| `acctw_MonthClose` | 1st of month 02:00 | prior month `MonthClose` |

Classic `DailyBilling` / DailyStorage stay enabled. On prod, **`NightlyFeesDb` is a last step of the classic 11 PM job** (not created by `06`).

## Views

- `acctw.v_uswr_mtd`
- `acctw.v_feecal_month`
- `acctw.v_members_usage_month`

## Local smoke test (2026-10-05 remicsdev)

Applied with `sqlcmd -I` (QUOTED_IDENTIFIER ON). Results:

| Check | Result |
|--------|--------|
| Harvest | 464 sessions + 1362 jobs from `web.daily_usage` |
| Re-harvest | 0 new rows (idempotent) |
| Nightly Sep 1–Oct 1 | ok (fees + db); disk only on **2026-10-02** (`fileStorage_temp` only has that day here) |
| Month close Sep 2026 | 144 metric rows |
| Rogers `mdbstorage_kb` | **11917.36** — matches ReportCombinedNew |
| Rogers Sep fee alltot / xreplace | **36189366 / 67040121** — matches workbook |
| Sep connect/logins | NULL — expected on this restore (`WEB_CONN` aged out of recent `daily_usage`) |

Output: `smoke-test-out.txt`

**sqlcmd tip:** always use `-I` when applying these scripts.
