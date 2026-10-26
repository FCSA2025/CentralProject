---
name: Accounting warehouse redesign
overview: "Replace the fragile daily_usage / accumulating monthly-summary pipeline with a new accounting schema: long-lived event facts, idempotent daily snapshots, and published monthly metrics that ReportCombined/USWR can read without Excel reconstruction."
todos:
  - id: ddl-acctw
    content: "Design/apply acctw DDL: facts, daily snapshots, usage_daily, metric_monthly, job_run, report views"
    status: pending
  - id: harvest-facts
    content: "SQL Agent harvest: copy web.daily_usage into session_fact/job_cpu_fact on a short interval (no C# required)"
    status: pending
  - id: nightly-jobs
    content: "Idempotent nightly procs: disk, db storage, fee alltot/xreplace, usage_daily, job_run completeness"
    status: pending
  - id: month-close
    content: Month-close into metric_monthly; views matching USWR and feecal sheets
    status: pending
  - id: reconcile-alerts
    content: 30-day reconcile vs reconstructed workbook + Agent alerts on missing/failed job_run
    status: pending
---

# Robust member accounting store (greenfield)

Saved 2026-10-04 for implementation tomorrow. Cursor plan copy: `accounting_warehouse_redesign`.

Start here: **10 tables created once (schema `acctw`)**, SQL Agent harvest (no C#), dual-run beside classic `DailyBilling` until numbers match.

## Why the current design loses data

Today’s path is **short-lived events → one-shot daily rollup → accumulating monthly row**.

```mermaid
flowchart LR
  writers[SesUtils BiUtil DailyStorage] --> facts[web.daily_usage 3to4_day_window]
  facts --> rollup[DailyBilling SumProgsDaily]
  rollup --> monthly[mthly_usage_summary accumulates]
  monthly --> reports[USWR fee report tables Excel]
```

Failure modes we already hit:

- **Connect/CPU facts expire.** `web.daily_usage` is the only event log; after ~3–4 days (and failed month-archive tables like `acct.Sep2026daily_usage`) you cannot rebuild. Sep 2026 had 2 raw rows on this restore.
- **Rollup is not idempotent.** `FeeCalcTS` **adds** the full channel inventory into `mdbfeevalue` every day. `SumStorageDaily` **adds** into monthly totals. Missing a day, running twice, or a bad `samplecount` (Aug=62) corrupts the month. Reports then divide by `runcount` to undo the accumulation.
- **Snapshots never land.** Disk scan still writes `fileStorage_temp`, but `filestorage` has been 0/NULL on monthly rows since **Aug 2023**. Report extract tables (`t_feecal*_report`) lagged June while **daily** `t_feecalalltot` / `t_feecalxreplace` kept going through Oct 1.
- **One fat monthly row.** `mthly_usage_summary` mixes connect, CPU, DB, disk, fees, TS/ES splits. A FeeCalc cursor miss leaves `webconnect` NULL even when program rows exist.
- **Excel is the system of record** when SQL extracts stall.

### What we actually know vs still unproven

Not one outage — several independent breaks, plus a design that cannot recover.

**Proven on this micsprod copy**

- **Disk (`filestorage`) died in Aug 2023.** Through Jul 2023 monthly `filestorage` was nonzero (Rogers ~4.2B that month). From Aug 2023 onward it is 0 for every operator. The scan still works: `fileStorage_temp` had ~56k files / ~1.22 GB as of late Sep 2026. `SumStorageDaily` builds `daily_storage` from `dbstorage_temp` only — it never merges `fileStorage_temp`. So file bytes never reach the monthly row. That is a **pipeline/code gap**, not “userdirs vanished.”
- **Connect/CPU raw rows do not last.** `web.daily_usage` max date was recent but almost empty (Jan 2025 1620 rows, Aug 2025 204, Sep 2026 **2**). Month-named archives (`acct.Sep2026daily_usage`) were **empty**. If DailyBilling misses a day, or you need to rebuild, the events are gone.
- **Fee *report* tables stalled; fee *daily* tables did not.** `dbo.t_feecalalltot` / `t_feecalxreplace` have daily rows through **2026-10-01**. `t_feecal*_report` (and the Excel extract) stopped at **June**. The inventory job kept running; the monthly rollup/extract did not.
- **USWR Excel was a June snapshot.** Classic MTD is one month per extract. Nobody re-ran it for Jul–Sep. That is operational, not a SQL crash.

**Strongly indicated, not fully walked in a debugger**

- `webconnect` / `processtime` **NULL for many members** while some still have `mthly_usage_programs` rows — likely SumProgsDaily cursor/`EXISTS`/operator padding, or FeeCalc inserting a summary row without usage.
- **Accumulation + `samplecount`** (Aug=62 vs 31 days) is a design bug: missing or double daily runs distort the month; reports then divide by `runcount` to paper over it.

**Not a total collapse:** DB storage (`mdbstorage` / `operastorage`) and fee daily snapshots kept calculating. We reconstructed Sep from those plus the fee daily tables. Connect/CPU we could only use where monthly rollups had already landed.

Do **not** patch those names. New schema, new jobs. Classic tables stay read-only until cutover.

---

## Design principles

1. **Separate stocks from flows.** Connect seconds and TSIP CPU are *events that add*. DB/disk/fee inventory are *point-in-time snapshots*. Never add a snapshot into a monthly total.
2. **Facts live for years**, not 3–4 days. Rollups can be replayed from facts.
3. **Idempotent days.** Each job is `DELETE WHERE as_of_date = @d` then insert (or MERGE on natural key). Safe to rerun yesterday.
4. **Publish once a month.** Daily tables are operational; monthly tables are what USWR/ReportCombined read.
5. **Completeness is a first-class table.** If Tuesday’s connect job didn’t run, we know before the month closes.
6. **Stable keys.** `operator` char(6) trimmed, `as_of_date date`, `metric_code` — no `char(8)` padding mismatches.

---

## How many tables — and we do **not** build new ones monthly

**10 physical tables, created once.** New days/months are **rows**, not new tables. That is the opposite of `acct.Sep2026daily_usage` / `acct.Oct2026filestorage_temp` (pre-created empty month tables that never got loaded).

| # | Table | Grows by |
|---|--------|----------|
| 1 | `acctw.session_fact` | one row per session end |
| 2 | `acctw.job_cpu_fact` | one row per billed job |
| 3 | `acctw.disk_file_fact` | one row per file per scan day (optional short retention) |
| 4 | `acctw.db_storage_daily` | one row per operator per day |
| 5 | `acctw.disk_storage_daily` | one row per operator per day |
| 6 | `acctw.fee_alltot_daily` | one row per operator per day |
| 7 | `acctw.fee_xreplace_daily` | one row per operator per day |
| 8 | `acctw.usage_daily` | one row per operator + function per day |
| 9 | `acctw.metric_monthly` | one row per operator + metric per **month** (INSERT on month-close) |
| 10 | `acctw.job_run` | one row per job per `as_of_date` |

Plus **2–3 views** (not tables): e.g. `v_uswr_mtd`, `v_uswr_ytd`, `v_feecal_month` — `SELECT` over `metric_monthly`. Also `v_members_usage_month` for Members Usage.

Optional later: partition the fact tables by month **inside the same table**. Still one table name; no `CREATE TABLE …Sep2026`.

### Retention (how long we keep the raw data)

| Data | Keep online | After that |
|------|-------------|------------|
| **Raw connect sessions** (`session_fact`) | **3 years** | Archive DB or cold backup; do not delete until archived |
| **Raw job CPU rows** (`job_cpu_fact`) | **3 years** | Same |
| **Per-file disk listing** (`disk_file_fact`) | **90 days** | Drop file-level rows; **keep** operator daily totals in `disk_storage_daily` |
| **Daily snapshots** (db, disk totals, fees, usage_daily) | **3 years** online | Then archive; monthly metrics still stand alone |
| **Monthly published metrics** (`metric_monthly`) | **Indefinite** (small) | This is the report system of record |
| **Job run log** | **3 years** | Enough to prove a day ran |

---

## New schema `acctw`

### Layer A — append-only facts

Harvest from `web.daily_usage` (no C#). Disk file rows copy from existing `fileStorage_temp`.

Connect/CPU are **copied out of `web.daily_usage` often enough that they never live only in the 3–4 day window.** Optional later: C# dual-write if harvest ever lags the purge.

### Layer B — daily snapshots (stocks)

`db_storage_daily`, `disk_storage_daily`, `fee_alltot_daily`, `fee_xreplace_daily` — **that day’s inventory**, not accumulated.

### Layer C — `usage_daily`

operator + as_of_date + function_code, rebuilt from facts.

### Layer D — `metric_monthly`

`billing_year`, `billing_month`, `operator`, `metric_code`, `metric_value`, `unit`, `computed_at`

Month close overwrites that year/month. **No samplecount.**

### Layer E — `job_run`

Completeness log. Alert on missing/fail. Harvest lag warn > 6 hours, page > 24 hours.

---

## Daily / monthly jobs (SQL Agent only)

- **Harvest (every 15–60 min):** copy new `web.daily_usage` into `session_fact` / `job_cpu_fact`.
- **Nightly:** disk/db/fee snapshots, `usage_daily`, `job_run`.
- **Month close:** `metric_monthly`.

**A few hours of Agent downtime:** catch up from watermark; no loss. Loss only if `web.daily_usage` is purged while harvest is behind (treat **~2 days** as the practical ceiling). Do **not** use INSERT triggers.

Leave classic `DailyBilling` / DailyStorage enabled until a month of matching numbers.

---

## Members Usage

Same facts fill `Usage2026` connect hours, TSIP runs, CPU, logins. TS files if present on `daily_usage`. Site-count footer = extra month-close query on `mt_site`/`me_site`.

---

## Will this break the old system?

**No.** New `acctw` schema + extra Agent jobs only. No drops of classic tables. No C# required for v1.

## Implementation status

Scripts live in `docs/remicsdev/accounting-source-data/acctw/`. Remicsdev `micsprod` has schema, procs, views, and Agent jobs (dual-run beside classic).

| Target | Value |
|--------|--------|
| Database | **`micsprod`** (same name on remicsdev and production) |
| Engine | **SQL Server 2014** — procs/views use `IF OBJECT_ID … DROP` + `CREATE` (no `CREATE OR ALTER`) |
| Apply | `sqlcmd -I -d micsprod` |

### Disk path / drive mapping

`acctw` never walks the filesystem. Nightly disk facts come from `acct.fileStorage_temp`, filled by **DailyStorage.exe** on the IIS host:

`{WebDrive}\Inetpub\{SiteType}\mics\userdirs`

SQL Agent on the SQL host may not see that drive. Preflight on IIS: `acctw/07_userdirs_inventory_test.ps1`.

### Production apply order

1. `01_ddl.sql` → `04_month_close.sql` (2014-safe)
2. `05_smoke_test.sql` once harvest has data
3. `06_sql_agent_jobs.sql` (classic DailyBilling stays enabled)
4. On IIS: `07_userdirs_inventory_test.ps1 -SiteType mics` (optional `-SqlServer`)

Details and remicsdev smoke results: `acctw/README.md`.

**Next pickup (1 Nov 2026):** [ACCTW-NOVEMBER-MONTH-CLOSE.md](ACCTW-NOVEMBER-MONTH-CLOSE.md) — verify October `MonthClose` and report views.

Out of scope for v1: RemIcs Accounting UI, Spectrum budget, writing reconstructed Excel into production `acct` tables.
