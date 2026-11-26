# Classic ProcessESFileSQL fixtures

These files are for the **SQL Agent** job `ProcessESFileSQL` (`usp_ES*` on `remicsdev`), inbox `D:\updates\ESFiles\RelInbox` — not the rewrite MeUpdate path (`primary\UnprocessedESFiles`).

For **full A/N/U/B/D** classic coverage prefer Phase 0.5:

`tests/remicsdev/fixtures/files/classic-circular/phase05/` (correct ZK field-3 cmds).

| File | Purpose |
|------|---------|
| `esvalok.txt` | No-change validate smoke against existing `=DND30` |
| `phase0es1_add.txt` / `phase0es1_del.txt` | Thin A/D smoke for `=P0ES1` (ZK lines set cmd_azim=N — superseded by phase05) |

Drop with:

```powershell
.\scripts\Simulate-RemicsDevEsArrival.ps1 -Source '.\tests\remicsdev\fixtures\files\es-sql-job\phase0es1_add.txt' -Submitter fwmda -PdfName p0es1 -StartJob
```

Do **not** use `circular/seq10` ES files for this job without fixing ZK cmds and PK assumptions — those fixtures target MeUpdate.
