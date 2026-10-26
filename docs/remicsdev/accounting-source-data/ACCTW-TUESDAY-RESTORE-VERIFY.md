---
name: Tuesday acctw restore verify
saved: 2026-10-05
revisit: 2026-10-13
overview: "After next Monday’s prod→local micsprod restore (default check day: Tuesday 2026-10-13), run a new read-only verification script on remicsdev to confirm production acctw schema and job-written data landed in the restored database."
todos:
  - id: add-verify-sql
    content: Add acctw/08_restore_verify.sql (read-only gates + PASS/FAIL banner)
    status: pending
  - id: readme-tuesday
    content: Document Tuesday-after-Monday-restore verify command in acctw/README.md
    status: pending
  - id: run-oct13
    content: "On 2026-10-13 after Monday restore: run 08, save restore-verify-out.txt, confirm PASS"
    status: pending
---

# Tuesday local verify: acctw data after Monday restore

Parked **2026-10-05**. Revisit **Tuesday 2026-10-13** (after Monday 2026-10-12 prod→local restore).

Cursor plan copy: `tuesday_acctw_restore_verify_89ca0e86.plan.md`

## Timing (locked)

- Saved on **Monday 2026-10-05** after applying acctw on **production**.
- Local `micsprod` is overwritten from prod **every Monday**. The 2026-10-05 morning restore almost certainly **does not** include that day’s prod deploy + Agent runs.
- **Run the verify on Tuesday 2026-10-13**, after the **Monday 2026-10-12** restore. That copy should contain prod `acctw` objects plus roughly a week of harvest/nightly/`job_run` history (month-close only if the 1st-of-month job fired, or if smoke/`MonthClose` was run manually on prod).

If an ad-hoc restore is taken earlier after jobs have run on prod, the same script can be used then.

## What the restore brings (and what it does not)

```mermaid
flowchart LR
  prodJobs[Prod_SQL_Agent_acctw_jobs]
  prodDb[(Prod_micsprod_acctw)]
  mondayRestore[Monday_restore]
  localDb[(Local_micsprod)]
  verify[08_restore_verify.sql]
  prodJobs --> prodDb
  prodDb --> mondayRestore --> localDb --> verify
```

- **In the DB backup:** schema `acctw`, all tables, views, procs, and **row data** written on prod (`session_fact`, snapshots, `job_run`, `harvest_state`, etc.).
- **Not in the user DB restore:** SQL Agent jobs live in **`msdb`**. Local remicsdev jobs are unrelated to “did prod write data?” — Tuesday is about **table contents**, not whether local Agent fires.

Do **not** use [`05_smoke_test.sql`](acctw/05_smoke_test.sql) for this check: it **mutates** (harvest, nightly, month-close). Tuesday needs a **read-only** pass/fail report.

## Deliverable before Tuesday

Add [`acctw/08_restore_verify.sql`](acctw/08_restore_verify.sql) (SQL 2014-safe, `SET NOCOUNT ON`, printable sections). Document one-liner in [`acctw/README.md`](acctw/README.md).

Run on remicsdev after restore:

```text
sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -d micsprod -I -i 08_restore_verify.sql -o restore-verify-out.txt
```

### Checks the script will print

1. **Schema present** — `acctw` exists; list expected tables/views/procs (fail clearly if missing → deploy never hit the restored backup).
2. **Row counts + date ranges** for:
   - `session_fact`, `job_cpu_fact` (harvest)
   - `db_storage_daily`, `fee_alltot_daily`, `fee_xreplace_daily`, `usage_daily` (nightly)
   - `disk_file_fact` / `disk_storage_daily` (only if prod had `fileStorage_temp` for those nights)
   - `metric_monthly` (may be empty until first month-close or manual close)
3. **`job_run` last 30 rows** — expect `status = ok` for `harvest` / `nightly_snapshots` with recent `as_of_date` / timestamps after deploy day.
4. **`harvest_state`** — `daily_usage` watermark and `updated_at` recent relative to restore-as-of time.
5. **Sanity samples** — `TOP` from `v_uswr_mtd` / `v_feecal_month` if any `metric_monthly` rows exist (informational if month-close has not run yet).
6. **Final banner** — e.g. `RESTORE_VERIFY: PASS` if schema exists and at least one of harvest facts or nightly dailies has rows with dates on/after deploy week; else `FAIL` with which gate failed.

### Pass / fail guide (what you should see)

| Result | Meaning |
|--------|---------|
| Schema missing | Prod backup predates `01_ddl` (or wrong DB). |
| Schema empty, no `job_run` | Objects deployed but Agent never ran / failed before backup. |
| Harvest rows + recent `job_run` ok | Prod harvest working; data survived restore. |
| Nightly dailies with recent dates | Prod nightly working. |
| Disk tables empty | Often OK if `fileStorage_temp` empty at nightly time — not an automatic FAIL. |
| `metric_monthly` empty | OK before first month-close; not a FAIL by itself. |

## Tuesday checklist (manual)

1. Confirm Monday restore finished (local `micsprod` is the new prod copy).
2. Run `08_restore_verify.sql` with `sqlcmd -I`; keep `restore-verify-out.txt`.
3. Skim `job_run` and harvest watermark vs expected prod window (~2026-10-05 through restore time).
4. Optional: in SSMS, compare one Rogers/RCTL fee or storage daily to classic `dbo.t_feecalalltot` / `acct.daily_storage` for the same date (spot check only).

## Out of scope

- No prod changes; no re-apply of `01`–`06` on local for this test (restore is the source of truth).
- No enabling/fixing of local Agent schedules as proof of prod data.
- No Excel / ReportCombined rebuild.
