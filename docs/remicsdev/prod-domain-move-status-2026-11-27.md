# Domain-move status — 2026-11-27

Working plans: [prod-domain-move.md](prod-domain-move.md), [prod-domain-move-plan.md](prod-domain-move-plan.md).

**Bottom line:** Pre-join SQL for ES/procs is done (`05` `PASS`). Architecture clarified: **two prod-domain websites** → `micsprod` and `ReMicsDev` on PRODSQL; each loads **only its own** RelInbox; DB **compare jobs** for testing; **no** post-cutover load from `cloudmicsdev` / `REMICS_DEV`. **`ReMics ProcessTSFile` is required** (not optional). Domain join not started.

## Target shape (clarified 2026-11-27)

| Piece | Role |
|-------|------|
| `micsprod` + `.104` website | Live production MICS; `ProcessTSFile` / AllInOne when enabled |
| `ReMicsDev` + `IIS-REMICS-PROD` website | remicsdev after cutover; **`ReMics ProcessTSFile`** + **`ReMics ProcessESFileSQL`** → RelInbox on that box only |
| TSIP dual-run + compare jobs | **Every TSIP runs against both `micsprod` and `ReMicsDev`**; capture + nightly compare jobs (`tsip_compare` / plan §9). Separate from RelInbox loaders. Create disabled before cutover; enable when both sites are writing studies. |
| `REMICS_DEV` / `ReMicsProd` / `ProcessTSFileSQL` | Dev/LAML only after cutover; **not** how the moved site loads TS |

## How far along

| Area | Progress | Notes |
|------|----------|-------|
| DC Phase 0 / RelInbox 1–5 / item 7 / GPO | Done | |
| `ReMicsDev` clone+overlay | Done | Queues empty |
| `05` proc + ES job + AllInOne cleanup | Done | `overall=PASS` |
| `ReMics ProcessESFileSQL` | Done disabled | RelInbox → `ReMicsDev` |
| `ReMics ProcessTSFile` | **Required — not created yet** | Same pattern as ES; enable after cutover |
| Compare (`tsip_compare`) jobs | Planned, not built on PRODSQL | Can draft/create **disabled** before cutover |
| `web.config` §7 table | Documented | Apply only at cutover; no domain auto-detect |
| Item 11 | Open | Local admin / password store / snapshot |
| Join + cutover | Not started | |

## Findings (unchanged substance)

- PRODSQL 2014 SP3; collation match; 1433 prod→dev failed; `FCSA Mail Profile` only; no pool login yet.
- `05` fixed `user_schema`, billing, AssignReleaseType, `build_mail_attachments`; ES job + AllInOne RelInbox OK.
- `web.config` is static; cutover edit + DSN + pool in one window.

## What remains before cutover

| # | Item | Notes |
|---|------|-------|
| 1 | **Create disabled `ReMics ProcessTSFile`** | PRODSQL → `ReMicsDev`; inbox `\\IIS-REMICS-PROD\Updates\TSFiles\RelInbox`. Required for post-cutover TS from the remicsdev site. |
| 2 | **Verify TS load objects in `ReMicsDev`** | Procs (`usp_TSSelect` / load / import / …) and `t_ProcessingFilesListTS` (and related) present so the job can run against `ReMicsDev`, not `ReMicsProd`. |
| 3 | **Draft/create disabled TSIP dual-run compare jobs** | Every TSIP against both DBs; `tsip_compare` 15‑min capture + 03:30 nightly compare (plan §9) on PRODSQL. Leave disabled until both websites are producing studies. |
| 4 | **Confirm no `cloudmicsdev` paths on `ReMics*` jobs** | Job steps / Transfer already on `IIS-REMICS-PROD` RelInbox; after join re-ACL for `CLOUDMICSPROD` accounts. |
| 5 | **Item 11** | Local-admin `runas`; password store off this profile; snapshot owner. |
| 6 | **Cutover paper** | Walk §7; DNS `remicsdev.cloudmicsprod.ca`; prod `ADUser`/`ADKey` in password store. |
| 7 | **Optional: `.104` RelInbox** | Only if enabling production AllInOne; separate from remicsdev. |
| 8 | **Optional: re-run `00b`** | After TS job exists, checklist should show ProcessTS present. |

**Do not before cutover:** enable import/mail/reconcile jobs; create `AlertMailProfile`; create pool SQL login; flip live `web.config`/DSN; depend on `ProcessTSFileSQL` on `REMICS_DEV` for the moved site.

## Must wait for cutover

Join → pool login + grants → live config/DSN → re-ACL Updates → final data refresh → steps 8–10 (Reconcile, AlertMailProfile, enable **both** `ReMics ProcessESFileSQL` and `ReMics ProcessTSFile` after one Transfer each) → enable compare jobs when ready.

## Verify scripts

| Script | Purpose |
|--------|---------|
| [`00_VerifyReMicsDevPrep.sql`](sql/remicsdev-build/00_VerifyReMicsDevPrep.sql) | Clone/overlay |
| [`00b_VerifyRemainingPrep.sql`](sql/remicsdev-build/00b_VerifyRemainingPrep.sql) | Remaining checklist |
| [`05_FixOutstandingPrep.sql`](sql/remicsdev-build/05_FixOutstandingPrep.sql) | Applied `PASS` 2026-11-27 (ES + procs; **not** TS job) |
