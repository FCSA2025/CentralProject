# Phase 1 — classic RelInbox tree and share

Done 2026-11-27 on `IIS-REMICS-PROD` (`10.0.0.39`). Phase 0.5 closed the same day: [phase05-classic-circular-fixtures-2026-11-26.md](phase05-classic-circular-fixtures-2026-11-26.md).

Share `Updates` → `D:\updates`. Job paths were not changed. Both classic jobs stayed disabled.

## What Phase 0.5 proved

On `EC2AMAZ-9DKDM82\REMICS_DEV`, with both Agent jobs left disabled and started only by hand:

| Job | Database | Inbox used | Result |
|-----|----------|------------|--------|
| `ProcessESFileSQL` | `remicsdev` | `D:\updates\ESFiles\RelInbox` | A, LK, LK-back, N, U, B, D all `CompletedYN='Y'` |
| `ProcessTSFileSQL` | `ReMicsProd` | `D:\updates\_phase0\TSFiles\RelInbox` | A/N/U/D `CompletedYN='Y'`. B fails validate |

LK renames `=P05ES1` to `=P05ESX` and back on `main.me_site`, `me_ante`, `me_azim`, and `me_chan`. After delete, both locations are empty.

Classic TS validate rejects Blank (`B`): `Operation code is invalid - must be A(Add), D(Delete), N(No change), or U(Update)` on `CK,B` rows. ES accepts B. The TS B file's `TT` name must stay short (`p05ts_04_b`). The longer name `p05ts_04_b_EXPECTED_FAIL` dies in import with `String or binary data would be truncated` and never reaches validate.

`main.mt_site` uses `loc`, not `location`. A count on `location` misses `Q9P501` / `Q9P502`.

## Constraints Phase 1 must keep

- Do not point `ProcessTSFileSQL` at `\\10.0.0.67\d$\Updates\TSFiles\RelInbox` while that folder still holds the leftover `.txt` backlog (about 1776 files on 2026-11-26). Enabling it would load that backlog into `ReMicsProd`. Phase 0.5 used `D:\updates\_phase0\TSFiles\RelInbox` and put the job path back on `.67` afterwards.
- Leave `ProcessESFileSQL` and `ProcessTSFileSQL` disabled until the Phase 4 retest. `Remicsdev Update Queue Local` stays off for the same window so MeUpdate does not take files the classic jobs should load.
- Rewrite / MeUpdate stays on `D:\updates\primary\UnprocessedESFiles`. Classic Transfer and classic ES/TS jobs use `ESFiles\RelInbox` / `TSFiles\RelInbox` (Phase 3).
- `ProcessTSFileSQL` keeps writing `ReMicsProd`. `ProcessESFileSQL` keeps writing `remicsdev`. A shared folder does not put TS rows in the website database.
- Select requires an underscore in the file name (`submitter_...`). Files already listed in `t_ProcessingFilesListES` / `t_ProcessingFilesListTS` are not picked again.
- Classic ES azim command is ZK comma field 3 (`ZK,N,A,...` is Add). Do not reuse seq10 MeUpdate fixtures for `usp_ES*`.
- Grant modify on the new tree to `CLOUDMICSDEV\SQLService` (`xp_cmdshell` does the `dir` / `copy` / `del`), not only `SQLAgentService`.
- Domain-move docs historically named `\\10.0.0.39\d$\updates\primary\UnprocessedESFiles` for classic ES. Phase 5 retargeted those notes to `\\IIS-REMICS-PROD\Updates\...\RelInbox`.

## Phase 1 steps

On `IIS-REMICS-PROD` (`10.0.0.39`):

```text
D:\updates\
  TSFiles\RelInbox\
  TSFiles\RelInbox\RelCompleted\
  ESFiles\RelInbox\
  ESFiles\RelInbox\RelCompleted\
```

`ESFiles\RelInbox` already exists and was used for Phase 0.5. `TSFiles\RelInbox` on this server is not the live job path; the live TS job still reads `.67`.

1. Create any of those four folders that are missing. Leave `D:\updates\primary` in place.
2. Create share `Updates` → `D:\updates` (not `d$`).
3. Grant modify to `CLOUDMICSDEV\SQLService` and to the IIS pool account that drops website files.
4. From SQL, `xp_cmdshell 'dir \\IIS-REMICS-PROD\Updates\TSFiles\RelInbox'` and the ES equivalent must not return Access denied.

## Done 2026-11-27

The four folders were already on disk. `D:\updates\primary` was left in place.

| Item | Result |
|------|--------|
| Share | `Updates` → `D:\updates` |
| Share ACL | `BUILTIN\Administrators` Full; `CLOUDMICSDEV\SQLService` Change; `CLOUDMICSDEV\IISReMicsSer` Change |
| NTFS | Explicit Modify `(OI)(CI)M` on `D:\updates` for `SQLService` and `IISReMicsSer` (`remicsdevapp`) |
| SQL `dir` ES | `\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox` listed `RelCompleted`. No access-denied line |
| SQL `dir` TS | Same share, 824 `.txt` names, `bad_lines = 0` |

`xp_cmdshell` ran as the SQL Server service on `EC2AMAZ-9DKDM82\REMICS_DEV`. At the end of Phase 1, `ProcessESFileSQL` was still the `\\10.0.0.39\d$\updates\ESFiles\RelInbox` step and `ProcessTSFileSQL` was still the `.67` RelInbox steps. Both were disabled. Phase 2 changed those paths.

The local TS RelInbox already held **824** `.txt` files dated January–June 2026 (about 58 MB), separate from the `.67` backlog. Those files were left in place. See Phase 2.

## Phase 2 — done 2026-11-27

Job UNC now uses the named share. Both jobs stayed disabled. No inbox files were moved or deleted. The `.67` backlog was not copied onto this server. A weekly restore of `ReMicsProd` makes that old TS set a poor migration source, so the cutover starts from the current database rather than from those files.

| Job | Steps | Inbox UNC |
|-----|-------|-----------|
| `ProcessESFileSQL` | 1 (AllSteps: select, copy, delete) | `\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox` |
| `ProcessTSFileSQL` | 1, 2, 7 | `\\IIS-REMICS-PROD\Updates\TSFiles\RelInbox` |

`D:\updates\primary\UnprocessedESFiles` is still only named in the ES step comment. The live command has no `\\10.0.0.39\d$\updates\ESFiles\RelInbox` and no `\\10.0.0.67\d$\` TS path. Databases are unchanged: ES writes `remicsdev`, TS writes `ReMicsProd`.

The local TS RelInbox held **824** leftover `.txt` files through Phase 2–3. Phase 4 moved them aside for the retest.

## Phase 3 — done 2026-11-27

Website Transfer now drops into the classic RelInbox folders. MeUpdate / Update Queue stay on `D:\updates\primary` (+ `UnprocessedESFiles`). `Remicsdev Update Queue Local` stayed disabled.

| Path | Role |
|------|------|
| `exportForUpdate` TS | `D:\updates\TSFiles\RelInbox` (`Web_drive` + `updates\TSFiles\RelInbox`) |
| `exportForUpdate` ES | `D:\updates\ESFiles\RelInbox` |
| `dbupdate.ashx` `FindNewestStagingExport` | Same RelInbox folders (finds the Transfer drop for notify) |
| MeUpdate / `Invoke-RemicsUpdate*.ps1` / FCSA `update-pipeline-*.ashx` | Still `D:\updates\primary` and `UnprocessedESFiles` |
| Auto-processor safety-net | Still watches `primary` only — not RelInbox |

Deployed on this box: rebuilt `D:\inetpub\remicsdev\mics\bin\Tfileactions.dll` from `Tfileactions\TwsTabUtil.asmx.cs`, copied `RemIcsReWrite\dbupdate.ashx`, recycled `remicsdevapp`. Backups: `TwsTabUtil.asmx.cs.bak-phase3-2026-11-27`, `Tfileactions.dll.bak-phase3-2026-11-27`.

## Phase 4 — done 2026-11-27

Retest on the named-share RelInbox with `scripts/Run-Phase4ClassicRelInbox.ps1`. Both jobs stayed disabled except for manual `sp_start_job`. Update Queue Local stayed disabled.

| Check | Result |
|-------|--------|
| Preflight job UNC | ES/TS on `\\IIS-REMICS-PROD\Updates\...\RelInbox` |
| Transfer path in DLL / `dbupdate.ashx` | RelInbox strings present |
| Held TS leftovers | **824** files → `D:\updates\TSFiles\_phase4-held` (not restored) |
| ES cycle | A, LK, LK-back, N, U, B, D all `CompletedYN='Y'`; archived to RelCompleted; `=P05ES1`/`=P05ESX` net-zero |
| TS cycle | A/N/U/D `CompletedYN='Y'` and archived; B expected validate fail (`Operation code is invalid`); `Q9P501`/`Q9P502` net-zero |
| Interactive website Transfer UI | Not run this sitting — Transfer drop folders are the ones the jobs just used |

ES sample: `fwmda_261127145453_p04es01a.txt` … `fwmda_261127145557_p04es05d.txt`. TS sample: `fwmda_261127145607_p04ts01a.txt` … `fwmda_261127145649_p04ts05d.txt`. Failed B file held with the leftovers. RelInbox folders are empty of `.txt` after cleanup.

## Phase 5 — done 2026-11-27

Breakage audit after Phases 1–4. Domain-move docs updated to name `\\IIS-REMICS-PROD\Updates\...\RelInbox` instead of `\\10.0.0.39\d$\updates\primary\UnprocessedESFiles` for classic loaders.

| Risk | Finding |
|------|---------|
| Stuck `ActiveWorkingFileYN='Y'` | ES 0, TS 0 |
| Named share ACL | `Updates` → `D:\updates`; Administrators Full; `SQLService` + `IISReMicsSer` Change |
| NTFS on `D:\updates` | Explicit Modify for `SQLService` and `IISReMicsSer`; `SQLAgentService` Full; Everyone inherited Full still present |
| SQL `dir` RelInbox | ES and TS list `RelCompleted` only; no Access denied |
| Job enablement | Both classic jobs **disabled** |
| Job databases | ES → `remicsdev`; TS → `ReMicsProd` (path coherence ≠ TS website DB) |
| Update Queue / MeUpdate steal | Task disabled; auto-processor watches `primary` only, not RelInbox |
| `Install-CircularSeq10` / `Submit-RemicsDevDbUpdate` | Still MeUpdate `primary` / `UnprocessedESFiles` by design; synopsis notes clarified |
| FCSA admin / stale cleanup | Still `primary` (rewrite tree) |
| Email-queue `.67` / `EC2AMAZ-2013EDB` rules | Adjacent; unchanged; RelInbox is on `IIS-REMICS-PROD` |
| Filename underscore rule | Still required; junk names poison the list if selected |
| Path spelling | Share `Updates`; folders `TSFiles` / `ESFiles` / `RelInbox`; job UNC matches |
| Leftover TS backlog | **825** files under `D:\updates\TSFiles\_phase4-held` (not in RelInbox) |
| `primary` leftovers | Two unrelated `.txt` files still in `D:\updates\primary` (MeUpdate tree) |

Classic RelInbox is empty of `.txt` and ready. Jobs stay disabled until post-domain-cutover **step 10** in [prod-domain-move.md](prod-domain-move.md) (one Transfer each, then enable). Production `.104` RelInbox folders and PRODSQL AllInOne apply remain a separate cutover inside that same step.
