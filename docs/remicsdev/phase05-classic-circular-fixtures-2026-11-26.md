# Phase 0.5 — classic circular ES/TS fixtures (2026-11-26)

Between Phase 0 (smoke A/D only) and Phase 1 (inbox tree cutover), build **full command-coverage** cyclical PDF fixtures for classic T-SQL jobs.

## Goal

Exercise every common OK command on classic loaders before Phase 1:

| Cmd | Meaning |
|-----|---------|
| A | Add |
| N | No change |
| U | Update |
| B | Blank-Out (validate-legal) |
| D | Delete |

Plus ES optional **LK** (location rename) in `optional/`.

## Deliverables

| Item | Path |
|------|------|
| Fixtures + README | [tests/.../classic-circular/phase05/](../../tests/remicsdev/fixtures/files/classic-circular/phase05/) |
| Generator | [scripts/New-Phase05CircularFixtures.ps1](../../scripts/New-Phase05CircularFixtures.ps1) |
| Manifest | `phase05/manifest.json` |

## Classic ZK lesson (important)

`usp_ESImport` sets `cmd_azim` from **comma field 3**:

```text
ZK,N,A,N,=P05ES1,...   → cmd_azim = A   (correct add)
ZK,A,N,N,=P05ES1,...   → cmd_azim = N   (Phase 0 phase0es1 mistake)
```

Phase 0.5 ES files use the ISED/LEO field-3 shape.

## Inboxes

- ES: `D:\updates\ESFiles\RelInbox`
- TS: clean RelInbox (do not dump into `.67` backlog)

Rewrite MeUpdate stays on `primary\UnprocessedESFiles` / seq10.

## Run order

ES: add → LK to `=P05ESX` → LK back → n → u → b → del (`=P05ES1` / `=P05ESX` net-zero)  
TS: add → n → u → expected-fail B → del (`Q9P501`/`Q9P502` net-zero)

Jobs stay **disabled** between manual `sp_start_job` runs until Phase 1.

## Exit criteria for Phase 0.5

- [x] Full ES cycle `CompletedYN=Y` for A/N/U/B/D; site gone after del (2026-11-26, re-run 2026-11-27)
- [x] Full TS cycle: A/N/U/D pass; B fails validate (TS does not allow Blank-Out). Reconfirmed 2026-11-27
- [x] LK round-trip pass (2026-11-27): `=P05ES1` → `=P05ESX` → `=P05ES1` on site, ante, azim, and chan
- [x] Notes folded into [Phase 1 inbox plan](phase1-classic-relinbox-plan.md)

## Run results 2026-11-27

Runner: `scripts/Run-Phase05ClassicCircular.ps1` (ES and TS in one pass; TS re-run after the Blank fixture fix).

### ES (`ProcessESFileSQL` → `remicsdev`, RelInbox)

| Step | Result |
|------|--------|
| add / LK to / LK back / n / u / b / del | `CompletedYN='Y'`, `ErrorYN='N'` |
| After LK to | `=P05ES1` count 0; `=P05ESX` present on `me_site` (1), `me_ante` (1), `me_azim` (2), `me_chan` (2) |
| After LK back | Those counts reversed |
| After del | All eight counts 0 |

### TS (`ProcessTSFileSQL` → `ReMicsProd`, clean `_phase0` RelInbox)

| File | Result |
|------|--------|
| add / n / u / del | `CompletedYN='Y'`, `ErrorYN='N'` |
| B | `ValidatedYN='N'`, `ErrorYN='Y'`, `CompletedYN` null. `CK,B` rows: `Operation code is invalid - must be A(Add), D(Delete), N(No change), or U(Update)` |
| After del | `main.mt_site.loc` count for `Q9P501`/`Q9P502` = 0 |

The first B drop used `TT` name `p05ts_04_b_EXPECTED_FAIL` and died in import with `String or binary data would be truncated` (job step 3). The `TT` name is now `p05ts_04_b`. The file name stays `p05ts_04_b_EXPECTED_FAIL.txt`.

`main.mt_site` key column is `loc`. A check against `location` does not see these rows.

Both jobs left **disabled**. `ProcessTSFileSQL` path restored to `\\10.0.0.67\d$\Updates\TSFiles\RelInbox`.

## Run results 2026-11-26

Runner: `scripts/Run-Phase05ClassicCircular.ps1`

### ES (`ProcessESFileSQL` → `remicsdev`, RelInbox)

All five files `CompletedYN='Y'`, `ErrorYN='N'`, no `t_ESLoadRaw` error rows. After del: zero `main.me_*` for `=P05ES1`.

### TS (`ProcessTSFileSQL` → `ReMicsProd`, clean `_phase0` RelInbox)

| File | Result |
|------|--------|
| add / n / u / del | `CompletedYN='Y'` |
| **b (Blank)** | **FAIL** validate: `Operation code is invalid - must be A(Add), D(Delete), N(No change), or U(Update)` on `CK,B,...` (and likely SK/AK B) |

Classic TS validate accepts only A/D/N/U. ES accepts B. The TS B file is an expected fail; the 2026-11-27 re-run confirmed the validate message after the short `TT` name fix.
