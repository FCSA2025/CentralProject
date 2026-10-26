# ISED / TAFL landscape (remicsdev)

**Codebase:** remicsdev  
**Verified:** 2026-10-07 (filesystem, web source, batch source, SQL inventory on `EC2AMAZ-9DKDM82\REMICS_DEV`)  
**Related:** [ISED file processing & imports](ISED-FILE-PROCESSING.md) (clean → opers → PDF detail), [ISED table inventory](ISED-TABLE-INVENTORY.md), [LAML docs](../laml/), [Batch programs](../batch-programs.md), [Web app structure](../web-app-structure.md)

This document explains how ISED (Innovation, Science and Economic Development Canada) TAFL data is brought into MICS: the web conversion wizards, the C# batch loaders, and how that differs from the LAML match pipeline.

For step-by-step alteration of the raw extract, operator matching/creation, and how the TS PDF is built for Validate → Update, see **[ISED-FILE-PROCESSING.md](ISED-FILE-PROCESSING.md)**.

---

## Executive summary

ISED work is **not one program**. Two independent pipelines share the same Government of Canada CSV extracts:

| Pipeline | Entry | Output | Purpose |
|----------|-------|--------|---------|
| **Conversion wizards** | `ISEDTSInfo` / `ISEDESInfo` / `ISEDTSComp` | Run-scoped `ISEDCleaned*` → PDF tables → `main` | Build/update MICS TS/ES member data from TAFL |
| **LAML load** | `impTAFL.aspx` → `IsedTaflToTable.exe` | `{schema}.IsedTafl_YYYYMMDD` → `ISEDTafl_Input` | Dated SQL dump for TAFL↔MDB link matching |

The wizards do **not** call `IsedTaflToTable`. Cleaning is in-process C#/VB in the ASP.NET pages.

Adjacent (not the ISED conversion wizards):

- `ComsearchToTAFL.exe` — Comsearch CSV → TAFL-shaped CSV for **COMS** wizards
- `T5aPolygons.exe` — ISED Tier-5 KML → polygon SQL tables

---

## Mental model

```mermaid
flowchart TB
  subgraph source [ISED SMS extract]
    FixeZip["TAFL_LTAF_Fixe.zip/csv"]
    SatZip["TAFL_LTAF_Satellite.zip/csv"]
  end

  subgraph wizard [Web conversion wizards]
    TS["ISEDTSInfo I* runs"]
    ES["ISEDESInfo S* runs"]
    Comp["ISEDTSComp R* runs"]
    Clean["ISEDCleaned / Merged / Intermediate"]
    PDF["ft_isedout* / fe_isedes* PDF tables"]
    Main["main.mt_* / main.me_* via Update Mics Cmds"]
  end

  subgraph lamlPipe [LAML analytics path]
    Imp["impTAFL.aspx"]
    Batch["IsedTaflToTable.exe"]
    Dated["schema.IsedTafl_YYYYMMDD"]
    Input["ReMicsProd.dbo.ISEDTafl_Input"]
    Agent["usp_TtoMLAML / usp_MtoTLAML"]
  end

  FixeZip --> TS
  SatZip --> ES
  FixeZip --> Imp
  SatZip --> Imp
  Imp --> Batch --> Dated --> Input --> Agent
  TS --> Clean --> PDF --> Main
  ES --> Clean --> PDF --> Main
  Comp --> Clean --> PDF --> Main
```

---

## Web applications

Internal-only nav (restricted user list in `TnavigationLeft.aspx`). Live apps under `D:\inetpub\remicsdev\mics\`:

| App | Folder | Run ID | Source file | Role |
|-----|--------|--------|-------------|------|
| **ISED TS Conversion** | `ISEDTSInfo\` | `I%` (e.g. `I25A`) | `TAFL_LTAF_Fixe.csv` | Nationwide Fixed Service → TS PDF / main |
| **ISED ES Conversion** | `ISEDESInfo\` | `S%` (e.g. `S25C`) | `TAFL_LTAF_Satellite.csv` | Satellite → ES PDF / main |
| **ISED Member TS Replacement** | `ISEDTSComp\` | `R%` | `ISED.csv` | Company-scoped TS replacement |
| **TAFL LAML** | `Tfileactions\impTAFL.aspx` | date `yyyymmdd` | Fixe or Satellite zip via batch | Load dated `IsedTafl_*` tables |

Compiled DLLs: `mics\bin\ISEDTSInfo.dll`, `ISEDESInfo.dll`, `ISEDTSComp.dll`.

**Not** the LAML matcher: `mics\LAML\` is an empty MVC stub. Production match is SQL Agent (`usp_TtoMLAML` / `usp_MtoTLAML`) — see [laml/](../laml/).

Stale nav references to `ISEDInfo\*` are obsolete; use `ISEDTSInfo` / `ISEDESInfo` / `ISEDTSComp`.

### Staging directories (no browser FileUpload)

CSVs are pre-placed under:

```text
D:\inetpub\remicsdev\ISED\{runid}\DATA\
```

Verified on disk (2026-10-07): `I25A`, `S25B`, `S25C`.

Wizard import writes `ISEDclean.txt` in that DATA folder, then bulk-loads SQL.

Logs: `D:\extractlogs\ISEDTSIMPError.txt`, `ISEDESIMPError.txt`, `{user}impTAFL.txt`.

### Connection / database

Sub-app `web.config`s are mostly binding redirects. Real settings in `mics\web.config`:

| Setting | Value (remicsdev) |
|---------|-------------------|
| ODBC DSN | `remicsdev` |
| SQL instance | `EC2AMAZ-9DKDM82\REMICS_DEV` |
| Database | `RemicsDev` |
| Schema | session `s_schema` (login user’s schema: `venn`, `hulme`, …) |

Shared mapping templates and lookups live in schema **`ised`** (not the user schema).

Sync helpers in wizards may pull from `remicsprod` / `micsproddev` into the local session DB.

---

## Wizard flow (TS / ES / Comp)

Typical menu order for **ISEDTSInfo** (ES and Comp are the same shape with different table/file names):

1. **Set Run ID** — `{schema}.ISEDTSRunids` / `ISEDESRunids` / `ISEDRunids`
2. **Import** — clean CSV → `ISEDclean.txt` → bulk copy → `ISEDCleaned{run}` (+ `ISEDCleanedraw{run}`); SQL fixes (longitude abs, power zeros, join `ISEDTStoMicsoper` / `ISEDEStoMicsoper`, geocode helpers)
3. **Edit mappings** — oper type, link member oper, SRSP/bands, polarity, amodel→acode, bandwidth equipment; ES also satellite type / included members
4. **Output** — merge → intermediate → generate PDF tables (`ft_isedout{run}_*` or `fe_isedes{run}_*`)
5. **Update Mics Cmds** — oprtyp checks, delete non-member main rows, update cmds, validate/export, email pack for prod (`ISEDTSOPERS{run}`, `ISEDESOPERS{run}`, etc.)

PDF validate of produced files uses normal MICS File/Open + Validate — not a special ISED-only validator.

### Clean pipeline (in-process)

1. Read raw CSV line-by-line → write `ISEDclean.txt` (strip accents, `|`, `#`, quotes, …)
2. Bulk-load into `{user}.ISEDCleaned{run}` (and raw/lic variants)
3. SQL post-fixes using `ised.*` maps
4. Merge / intermediate / genanums
5. Output builds standard FT/FE PDF table sets

There is **no** `ISEDCleaned.exe`.

---

## C# batch programs

Runtime on remicsdev: `D:\develbat\`. Source: `D:\MicsBatchProgs\MicsBat\` (`MicsBat.sln`). Entry points are `Main()` in the primary `.cs` file (no `Program.cs`).

| Executable | Source project | Role |
|------------|----------------|------|
| `IsedTaflToTable.exe` | `IsedTaflToTable\` | Download Fixe or Satellite zip from ISED → UTF-8 CSV → create/insert `{schema}.IsedTafl[_ES]_YYYYMMDD` (61 TAFL cols + 6 MICS cols) |
| `ComsearchToTAFL.exe` | `ComsearchToTAFL\` | Comsearch CSV → TAFL CSV file (no SQL); used by COMSTS wizards |
| `T5aPolygons.exe` | `T5aPolygons\` | ISED Tier-5 Area KML → SQL polygon table (older name: `ImportISEDtier5Areas`) |

Shared structures: `MicsBat\_DataStructures\TAFL.cs`, `_Utillib\DynTAFL.cs`.  
Web mirror of TAFL column model: `mics\_DataStructures\TAFL.cs`.

### `IsedTaflToTable` usage

```text
IsedTaflToTable <dbName> <TS|ES> [-t<tableName>]
```

Defaults: `IsedTafl_YYYYMMDD` / `IsedTafl_ES_YYYYMMDD` in the connected user’s schema. Invoked from `impTAFL.aspx` → `TwsTabUtil.impTAFL` → `JobSubmit` with `prog_dir` + `IsedTafltoTable`.

Unzip work dir used by the batch: `d:\perflogs`.

---

## Run ID conventions

| Prefix | App | Meaning |
|--------|-----|---------|
| `I` + year letter | ISEDTSInfo | Nationwide TS conversion (e.g. `I25A` = 2025 extract A) |
| `S` + year letter | ISEDESInfo | ES / satellite conversion |
| `R` + year letter | ISEDTSComp | Member/company TS replacement |

Live runids on RemicsDev (2026-10-07):

- `venn.ISEDTSRunids`: **I24C**, **I25A**
- `venn.ISEDESRunids`: **S25A**, **S25B**, **S25C**

`ReMicsImport.import` archives runs through **I26C**, **S26A**, **R24A/B**.

---

## Licensee / operator mapping

| Map | Where | Used by |
|-----|-------|---------|
| `ised.ISEDTStoMicsoper` / `ISEDEStoMicsoper` / `ISEDToMicsoper` | RemicsDev | Conversion wizards (licensee → MICS oper) |
| `TaflLicenseeNameToFcsaOper` | RemicsDev (`venn`/`dbo`), ReMicsProd, ReMicsImport | LAML Agent + older TafltoMdb UI |
| Link-match results | `t_LinkMatchMdbToTafl`, `t_LinkMatchTaflToMDB` (ReMicsProd); dated `LinkMatch_*` under `hulme` | TtoM / MtoT |

---

## Where historical tables live

| Database | Role |
|----------|------|
| **RemicsDev** | Live wizard work (`venn`, `hulme`, …) + shared `ised` schema + many dated `IsedTafl_*` snapshots |
| **ReMicsImport** | Long-term archive of cleaned/merged/PDF tables by run (`import` schema) |
| **ReMicsProd** | Production LAML input (`ISEDTafl_Input`), link-match tables, Agent jobs |
| **ReMicsTest** / **micsprod** | Additional copies / leftovers (see inventory) |

Full naming patterns and counts: [ISED-TABLE-INVENTORY.md](ISED-TABLE-INVENTORY.md).

---

## Quick reference — key paths

| What | Path |
|------|------|
| TS wizard | `D:\inetpub\remicsdev\mics\ISEDTSInfo\` |
| ES wizard | `D:\inetpub\remicsdev\mics\ISEDESInfo\` |
| Comp wizard | `D:\inetpub\remicsdev\mics\ISEDTSComp\` |
| LAML import UI | `D:\inetpub\remicsdev\mics\Tfileactions\impTAFL.aspx` |
| Staged CSV runs | `D:\inetpub\remicsdev\ISED\` |
| Batch exes | `D:\develbat\IsedTaflToTable.exe` (etc.) |
| Batch source | `D:\MicsBatchProgs\MicsBat\IsedTaflToTable\` (etc.) |
| Shared lookups | `RemicsDev.ised.*` |
