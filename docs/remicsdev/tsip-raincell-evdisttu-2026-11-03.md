# TSIP rain-cell distance — 2026-11-03

Earth-station run `LEO_TEV_ON` died on the 2012 server (build `230502-1201`) while inserting the antenna row for master station `=BMCE0624` (Drumquin) against proposed station `LEO_TEV` (Teviotdale). SQL Server rejected parameter 47, `evdisttu`, because it was not a finite float. Validation does not compute this distance, so the file came back clean.

The development program now finishes that file. Production `D:\prod\bin` was not changed. The 2012 executable is still the one that stops.

## What changed

`TeSubCalc.cs` places a rain-scatter cell by `rain-cell height / sin(elevation)`. A level hop makes that quotient infinite, and the antenna insert stops the run.

Two helpers in `TeSubCalc.cs` cover that:

- `RainCellScaleKm` keeps the existing 0.1 km floor, and uses that floor when the scale is infinite or not a number.
- `RainCellCapKm` returns the height-cap distance only when it is finite. Otherwise the cell stays where the geometry already placed it.

The four height-cap sites in `TeAnteRainCalcs` and `TeCalcScang` use those helpers. A normal elevation still takes the same cap as before.

Live source: `D:\MicsBatchProgs\MicsBat\TpRunTsip\TeSubCalc.cs`  
Deployed program: `D:\develbat\TpRunTsip.exe`, build `261103-1533/64-R`, 2026-11-03 15:33, SHA256 `6C72B4C03E9DE94BAF8E20E9DA9F6DA6F7D927E68108C4927F0C28B10035091D`.

The same build also recompiled `_Utillib.dll` and `_Auxlib.dll` into `D:\develbat`. Their source was not edited. The previous binaries of those two libraries were not kept.

## Richard's file on this build

Imported and validated as `compa.fe_LEO_TEV_ON_*`, parameter `compa.tp_leotevon_parm`, project `compa4_0`, against the restored `micsprod` on this server. Exit code 0. Elapsed 23 minutes. 1,268 terrestrial station groups passed. Six TS-to-ES cases. `=BMCE0624` is in the station summary and is not one of the six. Its hop elevation was 0.026° and the stored `evdisttu` was 7,378 km.

Reports: [ESFileTISPERRROR/dev-run-2026-11-03](ESFileTISPERRROR/dev-run-2026-11-03/). The same files are under `D:\temp\tsip-leo-tev-on\`.

## Rollback

The program that was in `D:\develbat` before this change is build `261028-1025/64-R` (2026-10-28 10:25, 322,560 bytes, SHA256 `8E6C358B475D348546CDCF11483FDD7A49BF60332EF505B9CA020CEC98A64E15`). That build already has the combined-run filename fix. It does not have the rain-cell guard.

| Copy | Path |
|------|------|
| Old executable | [tsip-raincell-2026-11-03/before/TpRunTsip.exe](tsip-raincell-2026-11-03/before/TpRunTsip.exe) |
| Old `TeSubCalc.cs` | [tsip-raincell-2026-11-03/before/TeSubCalc.cs](tsip-raincell-2026-11-03/before/TeSubCalc.cs) |
| Fixed `TeSubCalc.cs` | [tsip-raincell-2026-11-03/after/TeSubCalc.cs](tsip-raincell-2026-11-03/after/TeSubCalc.cs) |
| Same old executable on disk | `D:\MicsBatchProgs\MicsBat\backup-20261103-raincell\` |

Restore both the executable and the source:

```
powershell -File scripts\Restore-TpRunTsipRainCell.ps1
```

The script copies the saved executable back to `D:\develbat\TpRunTsip.exe` and the saved source back to `D:\MicsBatchProgs\MicsBat\TpRunTsip\TeSubCalc.cs`. It refuses to run while `TpRunTsip.exe` is running. It checks the executable hash before the copy. It does not touch `D:\prod\bin`.
