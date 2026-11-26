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

ES: add → n → u → b → del (`=P05ES1` net-zero)  
TS: add → n → u → b → del (`Q9P501`/`Q9P502` net-zero)

Jobs stay **disabled** between manual `sp_start_job` runs until Phase 1.

## Exit criteria for Phase 0.5

- [x] Full ES cycle CompletedYN=Y for all five files; site gone after del (ran 2026-11-26)
- [~] Full TS cycle: A/N/U/D pass; **B fails validate** (TS does not allow Blank-Out)
- [ ] Optional LK round-trip documented pass/fail (can defer)
- [ ] Notes folded into Phase 1 inbox plan

## Run results 2026-11-26

Runner: `scripts/Run-Phase05ClassicCircular.ps1`

### ES (`ProcessESFileSQL` → `remicsdev`, RelInbox)

All five files `CompletedYN='Y'`, `ErrorYN='N'`, no `t_ESLoadRaw` error rows. After del: zero `main.me_*` for `=P05ES1`.

### TS (`ProcessTSFileSQL` → `ReMicsProd`, clean `_phase0` RelInbox)

| File | Result |
|------|--------|
| add / n / u / del | `CompletedYN='Y'` |
| **b (Blank)** | **FAIL** validate: `Operation code is invalid - must be A(Add), D(Delete), N(No change), or U(Update)` on `CK,B,...` (and likely SK/AK B) |

**Fixture fix needed:** remove `B` from TS Phase 0.5 cycle (or mark TS B as expected fail). Classic TS validate accepts only A/D/N/U — not B. ES accepts B.
