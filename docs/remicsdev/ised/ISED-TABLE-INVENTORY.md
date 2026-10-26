# ISED / TAFL table inventory

**Verified:** 2026-10-07 on `EC2AMAZ-9DKDM82\REMICS_DEV`  
**Companion:** [ISED landscape](ISED-LANDSCAPE.md), [file processing & imports](ISED-FILE-PROCESSING.md)  
**Regen script:** [inventory-query.sql](inventory-query.sql) (writes row counts for name matches across online DBs)

Snapshot totals from the 2026-10-07 full scan (~2,147 matching tables):

| Database | Matching tables |
|----------|----------------:|
| RemicsDev | 703 |
| ReMicsImport | 647 |
| ReMicsTest | 532 |
| micsprod | 127 |
| ReMicsProd | 120 |
| MicsMin | 16 |

Most operational interest is **RemicsDev** (live), **ReMicsImport** (archive), and **ReMicsProd** (LAML).

---

## Naming patterns

| Pattern | Meaning | Typical schema |
|---------|---------|----------------|
| `ISEDCleaned{run}` | Cleaned TAFL rows for a conversion run | user / `import` |
| `ISEDCleanedraw{run}` | Pre-fix raw bulk load | user / `import` |
| `ISEDCleanedlic{run}` | Licence-level subset | user / `import` |
| `ISEDMerged{run}` | Merged working set | user / `import` |
| `ISEDIntermediate{run}` | Intermediate before PDF | user / `import` |
| `ISEDCompCleaned{run}` / `Merged` / `Intermediate` | Member TS replacement (R*) | user / `import` |
| `ft_isedout{run}_site\|ante\|chan\|…` | TS PDF table set | user / `import` |
| `fe_isedes{run}_site\|ante\|chan\|azim\|…` | ES PDF table set | user / `import` |
| `IsedTafl_YYYYMMDD` | Dated TS dump from `IsedTaflToTable` | `hulme`, `venn`, … |
| `IsedTafl_ES_YYYYMMDD` | Dated ES dump | user |
| `ISEDTafl_Input` | Stable LAML input (usually ReMicsProd) | `dbo` |
| `ised.*def` | Empty CREATE-TABLE templates | `ised` |
| `ISEDTStoMicsoper` / `ISEDEStoMicsoper` | Licensee → MICS oper maps | `ised` |
| `TaflLicenseeNameToFcsaOper` | Licensee → FCSA oper (LAML) | `dbo` / `venn` |
| `t_LinkMatchMdbToTafl` / `t_LinkMatchTaflToMDB` | Match result tables | ReMicsProd `dbo` |
| `LinkMatch_MdbToTafl_YYYYMMDD` | Dated historical match dumps | `hulme` |

Run ID suffix: `I`/`S`/`R` + 2-digit year + letter (e.g. `I25A`, `S25C`, `R24B`).

---

## RemicsDev — shared `ised` schema

Templates (`*def`, 0 rows) plus active lookups. Key non-empty tables (2026-10-07):

| Table | Rows | Role |
|-------|-----:|------|
| `ISEDTStoMicsoper` | 1129 | TS licensee → MICS oper |
| `ISEDEStoMicsoper` | 222 | ES licensee → MICS oper |
| `ISEDToMicsoper` | 1027 | Combined / legacy map |
| `ISEDtoMICSoperBU` | 1160 | Backup of map |
| `ISEDTSamodelacode2` | 1483 | TS antenna model → acode |
| `ISEDESamodelacode2` | 616 | ES antenna model → acode |
| `ISEDTSbweqpts` / `ISEDESbweqpts` | 27 / 27 | Bandwidth equipment |
| `ISEDpols` | 14 | Polarity |
| `ISEDsrsp_fcsabands` | 45 | SRSP / FCSA bands |
| `ISEDlatlongprov` | 34181 | Lat/long → province |
| `ISEDcalloperacct` | 26022 | Call / oper / acct |
| `ISEDacctbypcode` | 886 | Account by postal code |
| `ISEDESSatellites` | 166 | Satellite catalog |
| `ISEDESIncludememb` | 12 | ES included members |
| `ISEDESlocationdeletes` | 23 | ES location deletes |
| `ISEDgenanums` | 7733 | Gen anum helper |
| `ISEDTSRunStatusMaster` / `ISEDESRunStatusMaster` | 17 / 15 | Run status defs |
| `teragotraffic` | 87 | Terago-specific |

Empty `ISEDCleaneddef`, `ISEDMergeddef`, `ISEDIntermediatedef`, `ISEDComp*def`, etc. are cloned into user schemas per run.

---

## RemicsDev — pattern counts (user + dbo)

| Pattern | Table count |
|---------|------------:|
| `ISEDCleaned*` | 77 |
| `ISEDMerged*` | 32 |
| `ISEDIntermediate*` | 27 |
| `ft_ised*` | 116 |
| `fe_ised*` | 80 |
| `IsedTafl*` / `ISEDTafl*` | 22 |
| `LinkMatch*` | 18 |
| other ISED/TAFL-named | 331 |

### Active working schemas

| Schema | Notes |
|--------|-------|
| **venn** | Current TS/ES runs (`I24*`, `I25*`, `S22*`–`S25*`); runid tables; recent cleaned/PDF |
| **hulme** | Long series of `IsedTafl_*` dumps; older PDF/cleaned; dated `LinkMatch_*` |
| **frse**, **fmda2**, **rctl**, **xci** | Older PDF / cleaned archives |
| **import** | Some dated dumps (e.g. `IsedTafl_20240729`) also present |

### Live runids (venn)

| Table | Run IDs | Extracted dates |
|-------|---------|-----------------|
| `ISEDTSRunids` | I24C, I25A | 20241028, 20250226 |
| `ISEDESRunids` | S25A, S25B, S25C | 20241230, 20250226, 20250722 |

### Dated `IsedTafl_*` snapshots (RemicsDev)

| Schema | Table | Rows |
|--------|-------|-----:|
| hulme | IsedTafl_20221207 … 20240305 | ~106k–108k each |
| hulme | ISEDTafl_20250226 | 109509 |
| hulme | IsedTafl_20250327 | 109175 |
| hulme | IsedTafl_ES_20230227 | 8514 |
| venn | IsedTafl_20231129, _20240305, _20240729 | ~70k (subset dumps) |
| venn | IsedTafl_20250226 | 109509 |
| venn | IsedTafl_20250529 | 108773 |
| import | IsedTafl_20240729 | 69699 |
| dbo | ISEDTafl_Input | 109175 |

Prefer **ReMicsProd.dbo.ISEDTafl_Input** for current LAML Agent work; RemicsDev copies may lag or diverge.

---

## ReMicsImport — conversion archive

Primary archive schema: **`import`**. Also `dbo` helpers and scattered user-schema leftovers.

| Pattern | Table count |
|---------|------------:|
| `fe_ised*` | 176 |
| `ft_ised*` | 153 |
| `ISEDCleaned*` | 58 |
| `ISEDMerged*` | 25 |
| `ISEDIntermediate*` | 15 |
| `IsedTafl*` | 3 |
| other | 217 |

### Distinct run IDs in `import` (recent)

**TS (`I*`):** I23B, I23C, I24A, I24B, I24C, I24T, I25B, I25C, I26A, I26B, I26C  

**ES (`S*`):** S23B, S24A, S24B, S25A, S25B, S25D, S26A  

**Comp (`R*`):** R24A, R24B  

Each run typically leaves `ISEDCleaned*`, often `ISEDCleanedraw*` / `ISEDMerged*` / `ISEDIntermediate*`, and a full `ft_isedout*` or `fe_isedes*` PDF set.

`dbo` also holds older analytics helpers (`isedactivesitesall`, `TempISEDMICS`, `TaflLicenseeNameToFcsaOper`, empty legacy `TAFL_LTAF_Fixe`, etc.).

---

## ReMicsProd — LAML / analytics

Core `dbo` tables used by current Agent procs:

| Table | Rows | Role |
|-------|-----:|------|
| `ISEDTafl_Input` | 108548 | Active T↔M matcher input |
| `ISEDTafl_InputOld` | 109175 | Previous input snapshot |
| `TaflLicenseeNameToFcsaOper` | 61 | Licensee → FCSA oper |
| `t_LinkMatchMdbToTafl` | 11332 | MDB → TAFL matches |
| `t_LinkMatchTaflToMDB` | 57253 | TAFL → MDB matches |
| `t_MDB_to_TAFL_AllOperators` | 58958 | Broad M→T working set |
| `t_TAFL_to_MDB_AllOperators` | 151 | Broad T→M working set |
| `t_CleanISEDData` | 98110 | Older cleaned archive |
| `t_CleanISEDData_2020` | 92394 | 2020 archive |
| `t_CleanISEDData_oct_2020` | 95034 | Oct 2020 archive |
| `ised_base_rates` | 9 | Rate lookup |
| `fcsanotinised` | 1085 | FCSA not in ISED |
| `taflallactivesites` / `taflfixedactivesites` | 116k / 94k | Site helpers |
| `laml_job_run` | (timing log) | Agent step timings (P4) |

User schemas (`venn`, `fmda2`, `frse`, …) still hold sample/PDF leftovers from conversion work; treat as historical unless a run is actively staging prod updates.

LAML procedure docs: [../laml/LAML-PERFORMANCE-ASSESSMENT.md](../laml/LAML-PERFORMANCE-ASSESSMENT.md), [../laml/MtoTLAML-FIX-PLAN.md](../laml/MtoTLAML-FIX-PLAN.md).

---

## Other databases

| Database | Notes |
|----------|-------|
| **ReMicsTest** | Large mirror-like set (~532 matches); test copies of cleaned/PDF/IsedTafl patterns |
| **micsprod** | ~127 matches; prod-adjacent leftovers / sync targets referenced by wizard sync text |
| **MicsMin** | Small subset (~16); not a primary ISED store |

---

## Active vs archive (practical guide)

| Need | Look here |
|------|-----------|
| Current conversion run | RemicsDev user schema (`venn` for recent) + `D:\inetpub\remicsdev\ISED\{run}\DATA\` |
| Shared oper/band maps | `RemicsDev.ised.*` |
| Old conversion run PDF/cleaned | `ReMicsImport.import` first, then RemicsDev user schemas |
| Dated TAFL SQL dump | `RemicsDev.hulme.IsedTafl_*` or `venn.IsedTafl_*` |
| Live LAML matching | `ReMicsProd.dbo.ISEDTafl_Input` + link-match tables + Agent jobs |
| Licensee map for LAML | `ReMicsProd.dbo.TaflLicenseeNameToFcsaOper` |

---

## Regenerating this inventory

```powershell
sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -W `
  -i "E:\AIProjects\CentralProject\docs\remicsdev\ised\inventory-query.sql" `
  -o "E:\AIProjects\CentralProject\tmp-tsjob\ised-catalog-out.txt"
```

The script scans all online databases for table names matching `%ISED%`, `%Ised%`, `%Tafl%`, `%TAFL%`, or `%LicenseeName%` and returns `db, sch, tbl, rows`.
