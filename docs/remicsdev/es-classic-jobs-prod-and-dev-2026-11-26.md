# Classic ES SQL jobs — prod vs remicsdev (2026-11-26)

Snapshot of what the **SSMS sync scripts** define after the RelInbox / AllInOne alignment. Apply order and files: [sql/es-tsql-sync/README.md](sql/es-tsql-sync/README.md).

## Shared shape

Both environments use a **single T-SQL step** (`AllSteps`) that runs:

1. `usp_ESSelect` → 2. `usp_ESLoad` → 3. `usp_ESImport` → 4. `usp_ESValidate` → 5. `usp_ESUpdate` (incl. `usp_ESUpdateLK`) → 6. mark completed → 7. `usp_ESComplete` → archive copy + inbox delete.

| | Production | remicsdev |
|--|------------|-----------|
| Job name | `ESLoad - Production - AllInOne` | `ProcessESFileSQL` |
| Step DB | `micsprod` | `remicsdev` |
| Inbox | `\\10.0.0.104\d$\updates\ESFiles\RelInbox` | `\\10.0.0.39\d$\updates\ESFiles\RelInbox` |
| Completed | `...\ESFiles\RelInbox\RelCompleted\` | same pattern on `.39` |
| Enabled after script | **0** (disabled) | **0** (disabled) |
| Category | `Database Maintenance` | `Database Maintenance` |
| Schedule | attach/create `Run Every 20  mins.` | same |
| Script idempotency | drop job if exists, then recreate | same |

Rewrite / MeUpdate remains on `primary\UnprocessedESFiles` (separate tree). Classic jobs must not point there.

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
| Default inbox in live steps | `\\10.0.0.67\d$\...\TSFiles\RelInbox` (large backlog hazard) |
| Phase 0 / 0.5 test inbox | `\\10.0.0.39\d$\updates\_phase0\TSFiles\RelInbox` (temporary) |

## Phase 0.5 fixture run (2026-11-26)

- ES RelInbox cycle A/N/U/B/D: all completed OK.
- TS clean inbox: A/N/U/D OK; **B rejected by TS validate** (A/D/N/U only). See [phase05-classic-circular-fixtures-2026-11-26.md](phase05-classic-circular-fixtures-2026-11-26.md).
