# ISED file processing and imports

**Verified:** 2026-10-07 (wizard source under `mics\ISEDTSInfo` / `ISEDESInfo`, batch `IsedTaflToTable`, filesystem on remicsdev + remicstest)  
**Related:** [ISED landscape](ISED-LANDSCAPE.md), [table inventory](ISED-TABLE-INVENTORY.md), [LAML](../laml/)

This document records how a Government of Canada TAFL extract becomes MICS data: raw file locations, what the clean/import changes and why, how operators are matched/created, and how the TS “PDF” is built for the standard Validate → Update path.

---

## Two pipelines (do not conflate)

| Pipeline | Starts with | Ends with | Heavy data rewrite? |
|----------|-------------|-----------|---------------------|
| **Conversion** (`ISEDTSInfo` / `ISEDESInfo` / `ISEDTSComp`) | Staged CSV under `ISED\{run}\DATA\` | `ft_isedout*` / `fe_isedes*` → Validate → `main` | Yes |
| **LAML load** (`impTAFL` → `IsedTaflToTable.exe`) | Download zip to `d:\perflogs` | `{schema}.IsedTafl_YYYYMMDD` → `ISEDTafl_Input` | Minimal |

Conversion cleaning is **in-process** in the ASP.NET pages. It does **not** call `IsedTaflToTable`.

---

## Source files from the ISED website

Official SMS Authorization Data Extract URLs (used by `IsedTaflToTable` and by operators staging wizard DATA folders):

| Service | Zip / CSV name |
|---------|----------------|
| Fixed (TS) | `TAFL_LTAF_Fixe.zip` → `TAFL_LTAF_Fixe.csv` |
| Satellite (ES) | `TAFL_LTAF_Satellite.zip` → `TAFL_LTAF_Satellite.csv` |

Format: comma-separated, fields typically quoted; west longitudes **negative**; placeholder empties often `.` or `-`. Expect UTF-8; wizard workflow historically preferred Excel “UTF-8 BOM” save (accent stripping in code was disabled Dec 2021).

### Where originals still exist on disk (2026-10-07)

**remicsdev** (`D:\inetpub\remicsdev\ISED\`):

| Run | Original extract? | Notes |
|-----|-------------------|-------|
| S25C | Yes — `DATA\TAFL_LTAF_Satellite.csv` | Also has `ISEDclean.txt` |
| I25A | **No** Fixe zip/CSV | Only sync/check logs; cleaned SQL remains |
| S25B | Empty DATA | |

**remicstest** (`D:\inetpub\remicstest\ISED\`) — primary archive of downloads:

- Fixe zips with browser names: `TAFL_LTAF_Fixe (1).zip`, `(6)`, `(11)`, `(12)`, …
- Unzipped Fixe CSV: `I24B`, `I24C`, `I25B`, `I25C`, **`I26A`** (~58–59 MB)
- Satellite zips/CSVs across `S22*`–`S26A`

`D:\perflogs` (batch download target) does **not** retain TAFL zips long-term.

When the CSV is gone but a run was imported, `{user}.ISEDCleanedraw{run}` is the closest DB snapshot of pre–post-SQL-edit load data (e.g. `venn.ISEDCleanedrawI25A` still has negative longitudes; cleaned table has `Abs()` applied).

---

## Conversion pipeline (TS focus)

```text
ISED website zip
  → stage TAFL_LTAF_Fixe.csv in D:\inetpub\{site}\ISED\{run}\DATA\
  → Import: clean → ISEDclean.txt → bulk load ISEDCleaned{run} (+ raw copy)
  → post-load SQL (lng sign, Tx/Rx zeroing, Fortis rename, MICScompany, oper map)
  → map / create operators (ISEDTStoMicsoper → OPER SDF → main.sd_oper)
  → ISEDMerged{run} → ISEDIntermediate{run}
  → Build PDF → ft_isedout{run}_*
  → File/Open → Validate → Update Mics Cmds → Update main / email prod
```

ES is the same shape with `TAFL_LTAF_Satellite.csv`, `ISEDEStoMicsoper`, and `fe_isedes{run}_*` PDF tables. Comp uses `ISED.csv` and `ISEDComp*` tables (`R*` runs).

Primary code: `ISEDTSimport.aspx.cs` (clean/import/opers), `ISEDTSoutput.aspx.cs` (intermediate + PDF), `ISEDTSUpdateMicsCmd.aspx` (cmds / validate instructions).

---

## Step 1 — File clean (`TAFL_*.csv` → `ISEDclean.txt`)

Line-by-line in `Import_File()`:

| Change | Why |
|--------|-----|
| Commas inside quoted fields → space | Remaining commas become column separators |
| Remaining commas → `\|` | Pipe delimiter for the rest of the pipeline |
| Strip `'`, `"`, `#`, `\|` | Avoid SQL/parser breaks; pipes would collide with delimiter |
| Char 188 (`¼`) → space | Odd symbol seen in extracts |
| `\|.\|` → `\|\|` | Lone `.` is ISED “empty”, not a valid number |
| Append six empty fields + sequential `keyfield` | Slots for `MICSoper`, `MICSopnote`, `MICSoprtyp`, `MICScompany`, `RecordAction`, key |
| (ES) `"\."` → `"0."` for AnalogCapacityChannels | Same empty-dot problem on a numeric field |
| Diacritic strip | **Disabled** Dec 2021; rely on UTF-8 BOM file |

Output: `{run}\DATA\ISEDclean.txt`.

---

## Step 2 — Typed load into SQL

1. Read `ISEDclean.txt`, split on `|`.
2. Coerce types from template `ised.ISEDCleaneddef` (empty numerics → NULL; bad numbers → error).
3. Truncate **FrequencyAllocationName** (SRSP) to first two underscore segments when present.
4. Drop rows missing the first two key fields.
5. `SqlBulkCopy` into:
   - `{user}.ISEDCleaned{run}` — working table  
   - `{user}.ISEDCleanedraw{run}` — same snapshot for debugging before SQL edits  

---

## Step 3 — Post-load SQL on `ISEDCleaned{run}`

| Update | Why |
|--------|-----|
| `LongitudeWGS84 = Abs(LongitudeWGS84)` | ISED west = negative; classic MICS TS stores west as **positive** |
| On `TXRX = 'TX'`: zero Rx signal fields; clear standby Tx info | Tx rows must not carry Rx RF values |
| On `TXRX = 'RX'`: zero Tx ERP/power/H/V; clear standby | Rx rows must not carry Tx power |
| FortisBC rename for account `…080018661` | Known bad/variant licensee name |
| `MICScompany = AccountNumber` | MICS company key from ISED account |
| Join `ised.ISEDTStoMicsoper` → `MICSoper` / note / oprtyp | Account → MICS operator map |
| Unmapped accounts → insert map stubs + assign `TS####` | See operators section |
| Licensee address / postal cleanup → `ised.ISEDacctbypcode` | Normalize CA/US postcodes |
| One-off address typo fixes | Known bad addresses in extract |

Later import steps also build **`ISEDMerged{run}`** (TX/RX projected toward channel shape).

---

## Operators: match to FCSA / create new

Conversion does **not** use `TaflLicenseeNameToFcsaOper` (that is LAML). Matching key is **ISED AccountNumber** via `ised.ISEDTStoMicsoper` (ES: `ISEDEStoMicsoper`).

### Match existing FCSA / MICS opers

1. On import: `UPDATE Cleaned` from `ISEDTStoMicsoper` on `Accountnumber`.
2. Manual: **Link Member Oper** / **Edit ISED Account** — set `MICSoper` on map + Cleaned to an existing `main.sd_oper` member.
3. **Add Oper Type** — set `MICSopnote` / `MICSoprtyp` (must align with site rules, e.g. CT↔CC, FT↔FC).
4. Lookups verify oper exists in `main.sd_oper` (and membership where required).

### Create new operators

1. Unmapped accounts inserted into `ISEDTStoMicsoper` with `MICSoper = 'TS0000'`.
2. `assign_isedTS_opers` replaces each with next free **`TS####`** (`MAX(MICSoper)` where `LIKE 'TS%'`).
3. Cleaned updated with those codes.
4. **Write New Opers File** → `{ISED\{run}\OUT\ISEDTSOPERS{run}.txt}` (OPER SDF for `TS####` not yet in `main.sd_oper`). Requires every Cleaned row to have `MICSopnote`.
5. Operator imports that file into MICS, **Validates**, exports if corrected.
6. **Update Main Opers Table** (`updateMainOper`) merges into `main.sd_oper`.

New opers must exist in `main.sd_oper` **before** TS PDF Validate.

---

## Step 4 — Intermediate + TS “PDF” file

In MICS jargon a “PDF” is a **SQL table set** registered in `web.user_tables`, not a PDF document.

### Intermediate (`ISEDTSoutput`)

From Merged → `ISEDIntermediate{run}`:

- Pair TX/RX into channel-like rows  
- Fill missing antenna models (`UNK{call}TX/RX`); extend `ised.ISEDTSamodelacode2`  
- Sequence channels (`RecordAction`) for dups / same-freq hops / passives  
- Generate antenna numbers (`ISEDgenanums{run}`)  

### Build PDF

`ButtonPDF_Click`:

1. Drop/recreate `ft_isedout{run}_*` via `copyTSpdf("new", …)` from `tabledef.master_ft_*`  
2. Register in `web.user_tables_view`  
3. Walk Intermediate → insert `_site` / `_ante` / `_chan` (layouts from `master_ft_ante` / `master_ft_chan`)  

File name: **`isedout{run}`** (tables `ft_isedout{run}_site`, `_ante`, `_chan`, `_titl`, …).

### Standard import → Validate → Update

UI on Update Mics Cmds:

1. File → Open → TS Data → open `isedout{run}`  
2. **Validate** (normal `FtValidate` path)  
3. Export / update cmds as directed  
4. Update main / email production pack  

Prerequisites: cleaned + mapped data, mapping edits (bands, polarity, amodel, BW eqpt), opers in `main.sd_oper`, PDF registered.

---

## LAML load path (light touch)

`IsedTaflToTable.exe`:

1. Download Fixe or Satellite zip from ISED → `d:\perflogs`  
2. Unzip; ensure UTF-8 BOM  
3. Parse 61 fields; `DeLintFields`: lone `-` / `.` → empty  
4. Append six empty MICS columns + key  
5. CREATE/INSERT `{schema}.IsedTafl[_ES]_YYYYMMDD`  

No longitude sign flip, no Tx/Rx zeroing, no Fortis rename, no oper join. Oper mapping for LAML uses `TaflLicenseeNameToFcsaOper` and Agent procs (`usp_TtoMLAML` / `usp_MtoTLAML`) against `ISEDTafl_Input` on ReMicsProd.

---

## Key tables and files (quick reference)

| Object | Role |
|--------|------|
| `D:\inetpub\{site}\ISED\{run}\DATA\TAFL_LTAF_*.csv` | Staged original extract |
| `…\DATA\ISEDclean.txt` | Pipe-delimited clean file |
| `…\OUT\ISEDTSOPERS{run}.txt` | New OPER SDF for `TS####` |
| `ised.ISEDCleaneddef` | Column template for bulk load |
| `{user}.ISEDCleaned{run}` / `ISEDCleanedraw{run}` | Working / debug load |
| `ised.ISEDTStoMicsoper` | AccountNumber → MICSoper map (TS) |
| `{user}.ISEDMerged{run}` / `ISEDIntermediate{run}` | Pre-PDF shapes |
| `{user}.ft_isedout{run}_*` | TS PDF for Validate/Update |
| `{user}.IsedTafl_YYYYMMDD` | LAML-oriented dated dump |
| `ReMicsProd.dbo.ISEDTafl_Input` | Live LAML matcher input |

---

## Source code anchors

| Area | Path |
|------|------|
| TS clean/import/opers | `D:\inetpub\remicsdev\mics\ISEDTSInfo\ISEDTSimport.aspx.cs` |
| TS intermediate + PDF | `…\ISEDTSoutput.aspx.cs` |
| TS update cmds UI | `…\ISEDTSUpdateMicsCmd.aspx` |
| Link member / oper type | `ISEDTSLinkMembOper.aspx.cs`, `ISEDTSAddOperType.aspx.cs` |
| ES convert | `…\ISEDESInfo\ISEDESConvertData.aspx.cs` |
| LAML batch load | `D:\MicsBatchProgs\MicsBat\IsedTaflToTable\IsedTaflToTable.cs` |
| TAFL column model | `MicsBat\_DataStructures\TAFL.cs` / `mics\_DataStructures\TAFL.cs` |
