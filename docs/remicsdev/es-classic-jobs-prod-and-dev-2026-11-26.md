# Classic ES SQL jobs — prod vs remicsdev (2026-11-26)

Snapshot of what the **SSMS sync scripts** define after the RelInbox / AllInOne alignment. Apply order and files: [sql/es-tsql-sync/README.md](sql/es-tsql-sync/README.md).

## Shared shape

Both environments use a **single T-SQL step** (`AllSteps`) that runs:

1. `usp_ESSelect` → 2. `usp_ESLoad` → 3. `usp_ESImport` → 4. `usp_ESValidate` → 5. `usp_ESUpdate` (incl. `usp_ESUpdateLK`) → 6. mark completed → 7. `usp_ESComplete` → archive copy + inbox delete.

| | Production | remicsdev |
|--|------------|-----------|
| Job name | `ESLoad - Production - AllInOne` | `ProcessESFileSQL` |
| Step DB | `micsprod` | `remicsdev` |
| Inbox | `\\10.0.0.104\d$\updates\ESFiles\RelInbox` | `\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox` |
| Completed | `...\ESFiles\RelInbox\RelCompleted\` | `\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\RelCompleted` |
| Enabled after script | **0** (disabled) | **0** (disabled) |
| Category | `Database Maintenance` | `Database Maintenance` |
| Schedule | attach/create `Run Every 20  mins.` | same |
| Script idempotency | drop job if exists, then recreate | same |

Rewrite / MeUpdate remains on `primary\UnprocessedESFiles` (separate tree). Classic jobs must not point there. Website Transfer (`exportForUpdate`) writes RelInbox as of Phase 3 (2026-11-27); see [phase1-classic-relinbox-plan.md](phase1-classic-relinbox-plan.md).

## Production job extras (from script)

- After successful complete: copy inbox → RelCompleted, then **optional mirror** into remicsdev RelInbox (`\\10.0.0.39\d$\updates\ESFiles\RelInbox\`) if not already present, then delete from prod inbox.
- Owner in recreate script: `sa`.
- Proc companion script: harden `usp_ESSelect`; fix `usp_ESImport` `[micsprod].[dbo]` → `[dbo]` (LK kept).

Source of truth for recreate:

- `sql/es-tsql-sync/SSMS_01_micsprod_ES_procedure_fixes.sql`
- `sql/es-tsql-sync/SSMS_02_micsprod_ESLoad_Production_AllInOne_job.sql`

## remicsdev job

- Same AllInOne flow; **no** prod→dev mirror copy.
- Procs brought in line with prod LK path + remicsdev Select/Import hardening.
- Source: `SSMS_01_remicsdev_ES_procedures.sql`, `SSMS_02_remicsdev_ProcessESFileSQL_job.sql`.

## Related classic TS job (not rewritten in this sync)

| | remicsdev instance |
|--|-------------------|
| Job | `ProcessTSFileSQL` → `ReMicsProd` |
| Default inbox in live steps | `\\IIS-REMICS-PROD\Updates\TSFiles\RelInbox` (Phase 2, 2026-11-27; job still disabled) |
| Phase 0 / 0.5 test inbox | `\\10.0.0.39\d$\updates\_phase0\TSFiles\RelInbox` (temporary) |

## Phase 0.5 fixture run

Closed 2026-11-27. See [phase05-classic-circular-fixtures-2026-11-26.md](phase05-classic-circular-fixtures-2026-11-26.md).

- ES RelInbox: A, LK round-trip, N, U, B, D all `CompletedYN='Y'`. `=P05ES1` / `=P05ESX` net-zero.
- TS clean inbox: A/N/U/D OK. B fails validate (A/D/N/U only). `Q9P501` / `Q9P502` net-zero.
- Both jobs left disabled. TS path put back on the `.67` RelInbox. Phase 2 later moved both jobs to `\\IIS-REMICS-PROD\Updates\...` and left them disabled. Phase 4 (2026-11-27) retested those share paths end-to-end; see [phase1-classic-relinbox-plan.md](phase1-classic-relinbox-plan.md).
