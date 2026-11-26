# Phase 0 baseline — ProcessTSFileSQL / ProcessESFileSQL (2026-11-26)

## Job history before the test

| Job | Enabled | Step DB | Prior real completions |
|-----|---------|---------|------------------------|
| `ProcessESFileSQL` | was on (every 20 min) | `remicsdev` | Yes — 4 older `CompletedYN='Y'` rows (e.g. `tels1_*`, `fwmda_*esvalok`) |
| `ProcessTSFileSQL` | was on (every 20 min) | `ReMicsProd` | Yes — 85 `CompletedYN='Y'` rows |
| `ProcessTSFile` | off | — | out of scope |

Recent Agent “success” rows were almost all empty-inbox step-1 fails treated as quit-success. Remicsdev rewrite traffic uses Update Queue / MeUpdate, not these classic loaders.

## Setup done in Phase 0

1. Cleared stuck `ReMicsProd.t_ProcessingFilesListTS` ID 99 (`WindowsCodecsRaw.txt`, `ActiveWorkingFileYN='Y'`).
2. Disabled IIS task `\Remicsdev\Remicsdev Update Queue Local` (no `Update Queue Local` SQL Agent job on this instance).
3. Disabled `ProcessTSFileSQL` and `ProcessESFileSQL` schedules during controlled runs; started jobs manually with `sp_start_job`.
4. **TS inbox hazard:** `\\10.0.0.67\d$\Updates\TSFiles\RelInbox` held **1776** `.txt` files. After clearing the stuck active row, enabling the job would have started chewing that backlog into `ReMicsProd`. Phase 0 TS runs used a clean temporary inbox instead:
   - `D:\updates\_phase0\TSFiles\RelInbox` (+ `RelCompleted`)
   - Job UNC for the test: `\\10.0.0.39\d$\updates\_phase0\TSFiles\RelInbox`
   - Path restored to `\\10.0.0.67\d$\Updates\TSFiles\RelInbox` after the test; job left **disabled**.

## ES baseline (`ProcessESFileSQL` → `remicsdev`)

Inbox: `\\10.0.0.39\d$\updates\primary\UnprocessedESFiles` (unchanged).

| Result | Detail |
|--------|--------|
| Pipeline smoke | `esvalok.txt` as `fwmda_*_esvalok.txt` → steps 1–7, `CompletedYN='Y'` |
| Circular add/delete | New classic fixtures `tests/remicsdev/fixtures/files/es-sql-job/phase0es1_{add,del}.txt` (site `=P0ES1`) |
| Cycle | add → delete → add → delete; all `CompletedYN='Y'`; final `main.me_site` count for `=P0ES1` = **0** |

### Seq10 note (failed as classic input)

`circular/seq10` ES pair-1 is built for MeUpdate, not classic `usp_ESValidate` / `usp_ESImport`:

- Add against existing `SESLNDN1` → PK violation
- Delete file keeps `ZK,A,...` → azim treated as Add → PK violation
- Naive date padding also caused import truncation when polluted `t_ESLoadRaw` rows from other files lacked `OriginalFileName` filters inside `usp_ESImport`

Use `es-sql-job/phase0es1_*` (or `esvalok.txt`) for classic ES job tests.

## TS baseline (`ProcessTSFileSQL` → `ReMicsProd`)

| Result | Detail |
|--------|--------|
| Circular add/delete | `operator-import/universal/univts01-add.txt` / `univts01-del.txt` as `fwmda_*_univts01.txt` |
| Cycle | add → delete → add → delete; IDs 100–102+ `CompletedYN='Y'` |
| Path | Temporary `_phase0` inbox only (not the live 67 RelInbox) |

## Left disabled after Phase 0

- `ProcessTSFileSQL` — disabled, path back on `10.0.0.67` RelInbox
- `ProcessESFileSQL` — disabled, still on `UnprocessedESFiles`
- `\Remicsdev\Remicsdev Update Queue Local` — disabled

Re-enable only when ready for Phase 1+ or normal rewrite traffic.

## Fixtures added

- [tests/remicsdev/fixtures/files/es-sql-job/phase0es1_add.txt](../../tests/remicsdev/fixtures/files/es-sql-job/phase0es1_add.txt)
- [tests/remicsdev/fixtures/files/es-sql-job/phase0es1_del.txt](../../tests/remicsdev/fixtures/files/es-sql-job/phase0es1_del.txt)
- Existing: [tests/remicsdev/fixtures/files/es-sql-job/esvalok.txt](../../tests/remicsdev/fixtures/files/es-sql-job/esvalok.txt)

## Next: Phase 0.5

Full A/N/U/B/D cyclical fixtures (classic ZK field-3 cmds): [phase05-classic-circular-fixtures-2026-11-26.md](phase05-classic-circular-fixtures-2026-11-26.md).

## Carry into Phase 1

- Do not point `ProcessTSFileSQL` at the live 67 RelInbox while 1776 leftovers remain (or quarantine that folder first).
- Prefer a named share over `d$` when cutting over.
- Classic ES fixtures must stay MeUpdate-compatible only if you deliberately share one tree; otherwise keep classic RelInbox fixtures separate from seq10 rewrite fixtures.
- `usp_ESImport` updates some row types without `OriginalFileName` predicates — dirty `t_ESLoadRaw` rows from failed runs can truncate later imports.
- Use Phase 0.5 fixtures (`classic-circular/phase05`) for classic job soak; do not use seq10 for `usp_ES*`.
