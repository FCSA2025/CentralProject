# Phase 0.5 — classic circular fixtures (full cmd coverage)

Robust disposable fixtures for **classic** SQL Agent loaders:

| Job | Inbox |
|-----|-------|
| `ProcessESFileSQL` | `D:\updates\ESFiles\RelInbox` |
| `ProcessTSFileSQL` | `D:\updates\TSFiles\RelInbox` (prefer a clean temp RelInbox) |

**Not** for rewrite MeUpdate / `primary\UnprocessedESFiles` / seq10.

## Why this exists

Phase 0 and seq10 were thin on command coverage:

- seq10 ES is MeUpdate-shaped and broke classic `usp_ESValidate` / azim PK handling
- `phase0es1_*` only exercised A/D (and used `ZK,A,N,N`, which sets **cmd_azim = N** because classic Import reads ZK cmd as **comma field 3**)

Phase 0.5 covers **A → N → U → B → D** for key rows, with correct classic ZK shape:

```text
ZK,N,{cmd},N,location,call1,azim,...
```

## ES (`es/`) — site `=P05ES1`

| Order | File | Cmd | Intent |
|------:|------|-----|--------|
| 1 | `p05es_01_add.txt` | A | Insert site + ante + 2 azim + 2 chan |
| 2 | `p05es_02_n.txt` | N | No-change validate/update |
| 3 | `p05es_03_u.txt` | U | Update name / elev / notc |
| 4 | `p05es_04_b.txt` | B | Blank-Out (validate-legal; update may no-op) |
| 5 | `p05es_05_del.txt` | D | Delete all of the above |

Row types included: `TE,TD,SK,SD,AK,AT,AR,AS,ZK,CK,CT,CR`.

Optional LK (location PK rename): `optional/p05es_lk_*.txt` — only after add, before del.

## TS (`ts/`) — sites `Q9P501` / `Q9P502`

| Order | File | Cmd | Intent |
|------:|------|-----|--------|
| 1 | `p05ts_01_add.txt` | A | 2-site hop, 2 chans each |
| 2 | `p05ts_02_n.txt` | N | No-change |
| 3 | `p05ts_03_u.txt` | U | Rename / azim tweak |
| 4 | `p05ts_04_b_EXPECTED_FAIL.txt` | B | **Expected fail** — classic TS validate allows only A/D/N/U |
| 5 | `p05ts_05_del.txt` | D | Delete hop |

Happy-path TS cycle is **add → n → u → del** (skip B).

Row types: `TT,SK,SD,AK,AQ,AO,CK,CT,CR,CQ,CO`.

## Regenerate

```powershell
.\scripts\New-Phase05CircularFixtures.ps1
```

## Drop into classic inboxes (example)

```powershell
$stamp = Get-Date -Format 'yyMMddHHmm'
Copy-Item .\tests\remicsdev\fixtures\files\classic-circular\phase05\es\p05es_01_add.txt `
  "D:\updates\ESFiles\RelInbox\fwmda_${stamp}_p05es01a.txt"
# Start ProcessESFileSQL once; wait CompletedYN; then next file in order.
```

TS similarly into RelInbox (not the 1776-file backlog on `.67` without quarantine).

## Pass criteria (one full cycle)

- Each file: job `CompletedYN='Y'` (or classic TS equivalent success)
- After ES del: no `main.me_*` rows for `=P05ES1`
- After TS del: no `main.mt_*` rows for `Q9P501` / `Q9P502`
- Net-zero: start empty for these keys → end empty
