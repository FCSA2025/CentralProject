---
name: November acctw month-close test
saved: 2026-10-26
revisit: 2026-11-01
overview: "On 1 Nov 2026, verify October accounting numbers from acctw views after MonthClose. Dual-run beside classic. Do not re-run smoke or backfill unless coverage has gaps."
todos:
  - id: keep-jobs-oct
    content: Through 31 Oct keep harvest (30 min), classic 11 PM + NightlyFeesDb last, NightlySnapshots 01:30, MonthClose enabled
    status: pending
  - id: coverage-check
    content: Before 1 Nov confirm Oct 1–yesterday fee/DB days with no gaps; harvest job_run ok
    status: pending
  - id: wipe-watch
    content: Confirm NightlySnapshots 01:30 does not delete yesterday’s NightlyFeesDb rows when t_feecalalltot is still empty
    status: pending
  - id: nov1-monthclose
    content: "1 Nov ~02:00: acctw_MonthClose ok for 2026-10; query v_uswr_mtd / v_feecal_month / v_members_usage_month"
    status: pending
  - id: spot-check
    content: Spot-check one operator (e.g. Rogers) vs classic t_feecalalltot / daily_storage
    status: pending
---

# November test: October accounting from acctw

Parked **2026-10-26**. Revisit **Saturday 2026-11-01** (after `acctw_MonthClose` at 02:00 publishes October).

Scripts: [`acctw/`](acctw/). Warehouse design: [`ACCTW-WAREHOUSE-PLAN.md`](ACCTW-WAREHOUSE-PLAN.md).

## What was already done (do not redo unless broken)

| Item | Status on 2026-10-26 |
|------|----------------------|
| `acctw` schema, harvest, NightlySnapshots, MonthClose, views | On prod `micsprod` |
| `acctw.NightlyFeesDb` (`03b`) | On prod. Re-applied after NULL `admin_name` temp-table fail. Insert-only. `t_` then `foad` fallback. |
| One-shot backfill (`03c`) | Ran on prod for dates classic had and acctw was missing (start `2026-10-03`). Safe to re-run; skips existing keys. **Not** a standing job. |
| Classic DailyBilling / DailyStorage | Left enabled (dual-run) |

`NightlyFeesDb` copies **real** dated classic rows. It does **not** extrapolate missing days.

Do **not** run [`acctw/05_smoke_test.sql`](acctw/05_smoke_test.sql) on prod (it DELETE+INSERT nights). Do **not** run `MonthClose` for October before 1 Nov.

## Jobs that must still be running through 31 Oct

| Job / step | When | What it fills |
|------------|------|----------------|
| `acctw_HarvestDailyUsage` | every 30 min | `session_fact` / `job_cpu_fact` → later `usage_daily` |
| Classic 11 PM fee/storage, **last step** `EXEC acctw.NightlyFeesDb @as_of_date = CAST(GETDATE() AS date)` | daily | `fee_alltot_daily`, `fee_xreplace_daily`, `db_storage_daily` |
| `acctw_NightlySnapshots` | 01:30 | disk + `usage_daily`; also DELETE+reload fees/DB from `dbo.t_*` for **yesterday** |
| `acctw_MonthClose` | 1st of month 02:00 | prior month `metric_monthly` |

Harvest is the non-recoverable path: connect/CPU vanish from `web.daily_usage` in a few days. Fees/DB can be backfilled from classic tables with `03c` if a stretch is missing.

## Wipe risk (check before trusting October fees)

`NightlySnapshots` **deletes** yesterday’s `fee_*` and `db_storage_daily` then reloads from `dbo.t_feecalalltot` / `t_feecalxreplace` / `acct.daily_storage` only (no `foad` fallback).

If `t_feecalalltot` is still empty at 01:30, it can erase rows `NightlyFeesDb` wrote at 11 PM. After a couple of nights: yesterday’s fee rows should still be in `acctw` the next morning. If they vanish, stop relying on that DELETE (or confirm the classic `foad` → `t_` copy finishes before 01:30).

## Coverage check (run any day; run again 31 Oct)

```sql
SELECT 'fee_alltot' t, MIN(as_of_date) dmin, MAX(as_of_date) dmax, COUNT(DISTINCT as_of_date) ndays
FROM acctw.fee_alltot_daily WHERE as_of_date >= '2026-10-01'
UNION ALL
SELECT 'fee_xreplace', MIN(as_of_date), MAX(as_of_date), COUNT(DISTINCT as_of_date)
FROM acctw.fee_xreplace_daily WHERE as_of_date >= '2026-10-01'
UNION ALL
SELECT 'db_storage', MIN(as_of_date), MAX(as_of_date), COUNT(DISTINCT as_of_date)
FROM acctw.db_storage_daily WHERE as_of_date >= '2026-10-01'
UNION ALL
SELECT 'usage', MIN(as_of_date), MAX(as_of_date), COUNT(DISTINCT as_of_date)
FROM acctw.usage_daily WHERE as_of_date >= '2026-10-01'
UNION ALL
SELECT 'disk', MIN(as_of_date), MAX(as_of_date), COUNT(DISTINCT as_of_date)
FROM acctw.disk_storage_daily WHERE as_of_date >= '2026-10-01';

SELECT TOP 40 job_name, as_of_date, status, row_count, error_text, started_at
FROM acctw.job_run
ORDER BY started_at DESC;
```

Pass: fee/DB `ndays` = calendar days from 1 Oct through yesterday, no `nightly_fees_db` / harvest `fail` left unexplained.

If fee/DB has a gap: re-apply current `03b` if the NULL-admin error returns, then re-run `03c` (same start date is OK; insert-only).

## 1 Nov — after MonthClose

Confirm `job_run` has `month_close` / `as_of_date` = 2026-10-31 (or EOM) `status = ok`. Then:

```sql
SELECT * FROM acctw.v_uswr_mtd
WHERE billing_year = 2026 AND billing_month = 10
ORDER BY ISNULL(mdbstorage_kb, 0) DESC;

SELECT * FROM acctw.v_feecal_month
WHERE billing_year = 2026 AND billing_month = 10
ORDER BY ISNULL(fee_alltot_avg, 0) DESC;

SELECT * FROM acctw.v_members_usage_month
WHERE billing_year = 2026 AND billing_month = 10
ORDER BY ISNULL(connect_hours, 0) DESC;
```

Spot-check one operator vs classic `dbo.t_feecalalltot` / `acct.daily_storage` for October. Save output next to this folder if useful (`november-month-close-out.txt`).

These views are the report source. The old Excel / `t_feecal*_report` extract is still not wired.

## What October reports will and will not have

| Report | View | October quality |
|--------|------|-----------------|
| Fee cal | `acctw.v_feecal_month` | Good if fee dailies are complete (month average) |
| USWR DB storage | `acctw.v_uswr_mtd` | Good (EOM, or latest day in month if 31 Oct missing) |
| USWR / Members connect, CPU, TSIP | `v_uswr_mtd` / `v_members_usage_month` | Only days harvest actually caught; early October may be thin |
| Disk / private storage | `v_uswr_mtd` | Often empty — `fileStorage_temp` is overwritten; classic disk 0 since Aug 2023. Optional IIS `07_userdirs_inventory_test.ps1` |

## If MonthClose did not fire

```sql
EXEC acctw.HarvestDailyUsage;
EXEC acctw.NightlyFeesDb @as_of_date = '2026-10-31';  -- insert-only; skip if already present
EXEC acctw.MonthClose @billing_year = 2026, @billing_month = 10;
```

Do **not** call `NightlySnapshots` for catch-up of fees/DB (DELETE). Use `NightlyFeesDb` only.
