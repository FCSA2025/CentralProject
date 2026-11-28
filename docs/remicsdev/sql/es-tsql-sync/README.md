# ES T-SQL sync (remicsdev ↔ micsprod)

Bring classic ES file processing into the same AllInOne job shape and the same procedure behaviour, without overwriting remicsdev wholesale with a prod dump.

## Directory layout (saner RelInbox tree)

Classic T-SQL ES (this job) — parallel to `TSFiles\RelInbox`:

| Env | Inbox | Completed |
|-----|-------|-----------|
| remicsdev | `\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox` | `...\ESFiles\RelInbox\RelCompleted` |
| prod (.104) | `\\10.0.0.104\d$\updates\ESFiles\RelInbox` | `...\ESFiles\RelInbox\RelCompleted` |

Rewrite / MeUpdate stays on `D:\updates\primary\UnprocessedESFiles` (separate tree). Do not point this job at that folder.

## What changed in remicsdev (applied via Deploy-RemicsDevEsTsqlSync.ps1)

| Object | Change |
|--------|--------|
| `usp_ESSelect` | Keep remicsdev hardening (quoted `dir`, access-denied filter, underscore username) |
| `usp_ESImport` | Keep `[dbo].t_ESLoadRaw`; **add** prod `LK` → `RowDestination = 'location'` |
| `usp_ESValidate` | **Add** `LK` to allowed row types / op message; restore `@p_successYN` default |
| `usp_ESUpdateLK` | **Add** (from prod) |
| `usp_ESUpdate` | **Add** early `@mdate`/`@mtime` init (prod had this; remicsdev only declared them late) + `EXEC usp_ESUpdateLK ...` |
| Job `ProcessESFileSQL` | Replace 8-step clone with **AllInOne** matching prod; new RelInbox paths; **left disabled** |

## Prod minor fixes (SSMS scripts)

Under `micsprod/` and `SSMS_01_micsprod_*` / `SSMS_02_micsprod_*`:

| Object | Change |
|--------|--------|
| `usp_ESSelect.sql` | Same hardened Select as remicsdev |
| `usp_ESImport.sql` | `[micsprod].[dbo].t_ESLoadRaw` → `[dbo].t_ESLoadRaw` (LK kept) |
| Job AllInOne | RelInbox on `.104`; optional mirror into remicsdev RelInbox; left **disabled** |

Job/path snapshot: [es-classic-jobs-prod-and-dev-2026-11-26.md](../es-classic-jobs-prod-and-dev-2026-11-26.md). RelInbox folders exist. remicsdev Transfer (`exportForUpdate`) drops into RelInbox as of Phase 3 (2026-11-27). Enable jobs only after Phase 4 retest.

## Regenerate proc scripts from exports

```powershell
.\scripts\Generate-EsTsqlSyncScripts.ps1
```

Requires exports in `tmp-tsjob/es-proc-diff/`.

## Deploy (SSMS preferred)

**Job scripts are idempotent:** they `IF EXISTS` + `sp_delete_job` before `sp_add_job` so re-runs do not hit Msg 14261 (`@name already exists`). See `.cursor/rules/tsql-idempotent-scripts.mdc`.

### remicsdev (`EC2AMAZ-9DKDM82\REMICS_DEV`)

1. `SSMS_01_remicsdev_ES_procedures.sql` — five procs (`USE remicsdev`)
2. `SSMS_02_remicsdev_ProcessESFileSQL_job.sql` — recreate `ProcessESFileSQL` (`USE msdb`, disabled)

### micsprod / production job

1. `SSMS_01_micsprod_ES_procedure_fixes.sql` — Select + Import fixes (`USE micsprod`)
2. `SSMS_02_micsprod_ESLoad_Production_AllInOne_job.sql` — drop/recreate `ESLoad - Production - AllInOne` (`USE msdb`, disabled)

Regenerate SSMS scripts:

```powershell
.\scripts\Build-EsTsqlSsmsScripts.ps1
```

Optional PowerShell deploy (same content):

```powershell
.\scripts\Deploy-RemicsDevEsTsqlSync.ps1          # procs + job (disabled)
.\scripts\Deploy-RemicsDevEsTsqlSync.ps1 -Enabled # only if you intend to run
```
