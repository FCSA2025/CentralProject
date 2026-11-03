# acctw jobs and classic billing — findings 2026-11-03

What production is actually doing, from the job scripts, live `micsprod` counts, and `acct.daily_storage.create_time`. The Agent on `EC2AMAZ-9DKDM82` is not production. Restoring `micsprod` does not restore `msdb`.

## Classic is a next-morning write

`acct.daily_storage.create_time` is the clock time of the classic write. Each business day is stored the following morning between **06:11 and 06:14**. Checked live on 3 Nov 2026: 2 November was written at 06:11 that morning, 237 rows. `dbo.t_feecalalltot` has no write clock. The same seven days each have 26 operators, so the fee rollup is keeping the same pace. Classic is running.

23:15 and 01:30 are both before that write. 11:30 is after it.

## The four production jobs

Scripts supplied from production on 3 Nov 2026. All four are enabled and target `micsprod`.

| Job | Schedule | Step |
|-----|----------|------|
| `acctw_HarvestDailyUsage` | every 30 minutes | `EXEC acctw.HarvestDailyUsage` |
| `acctw_NightlyFeesDb` | daily 23:15, owner `sa` | Declares `@d = CAST(GETDATE() AS date)` and calls `acctw.NightlyFeesDb`. The illegal `CAST` expression is only in the job description. |
| `acctw_NightlySnapshots` | daily 01:30 | Harvest, then `EXEC acctw.NightlySnapshots` with no date (yesterday). |
| `acctw_MonthClose` | 1st of the month 02:00, owner `CLOUDMICSPROD\jscott` | Harvest, then `NightlySnapshots` with no date, then `MonthClose` for the previous month. |

`06_sql_agent_jobs.sql` creates the harvest, snapshot, and month-close jobs only. It does not create `acctw_NightlyFeesDb`. That job was added on production by hand. Its step was later corrected to use a variable.

On 3 Nov the fee job's step was updated so each run copies **today and yesterday**, and a second schedule **Daily 11:30 AM** (`113000`) was added. Insert-only: a second pass adds missing keys and does not change rows already stored. 11:30 is the pass that can see yesterday, because classic has written it at 06:12. 23:15 still looks up today, which classic has not written yet.

## Why fee days disappear

`acctw.NightlySnapshots` deletes yesterday's `fee_alltot_daily`, `fee_xreplace_daily`, and `db_storage_daily`, then reloads them from `dbo.t_feecalalltot`, `dbo.t_feecalxreplace`, and `acct.daily_storage` only. At 01:30 those classic rows for yesterday do not exist yet. The delete stands. Usage is rebuilt from harvest in the same procedure, so usage for that day can be present while fees are empty.

Live counts on 3 Nov, before the one-time backfill: classic fees and database storage exist for every day 1 Oct through 2 Nov. `acctw` fees and database storage match through 28 Oct and are empty for 29 Oct through 2 Nov. Usage is present for 29–31 Oct and 2 Nov. 1 Nov usage is empty.

`acctw_MonthClose` calls `NightlySnapshots` before it publishes. On the 1st at 02:00 that deletes the last day of the month being closed.

## What is still open

- One-time `EXEC acctw.NightlyFeesDb` for `2026-10-29` through `2026-11-02`. The new schedules only cover today and yesterday, so they will not go back for 29 Oct–1 Nov. 2 Nov is included so it does not wait for 23:15.
- `NightlySnapshots` still deletes fee and database rows. Until that delete is removed, a day copied at 23:15 is removed at 01:30 and only returns at the next 11:30 run, after classic has written it.
- Remove `EXEC acctw.NightlySnapshots` from `acctw_MonthClose` so the 1st of the month does not delete the end-of-month storage day before the report is built.
- Do not re-run the four `CREATE` job scripts. The jobs already exist.

## What this server's Agent is

`EC2AMAZ-9DKDM82\REMICS_DEV` has its own `acctw_HarvestDailyUsage`, `acctw_NightlySnapshots`, and `acctw_MonthClose`, created 5 Oct 2026 and enabled against the local `micsprod`. No job on this Agent calls `NightlyFeesDb`. Harvest rows dated 2–3 Nov with `row_count` 0 in a restored database are this local job, not production.
