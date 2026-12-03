# Domain-move status — 2026-11-27

Operator runbook: [prod-domain-move-cutover-runbook.md](prod-domain-move-cutover-runbook.md).

Historical/design plans: [prod-domain-move.md](prod-domain-move.md), [prod-domain-move-plan.md](prod-domain-move-plan.md).

Next-session handoff (22 preparation steps; model note included): [prod-domain-move-next-session-2026-12-01.md](prod-domain-move-next-session-2026-12-01.md).

Latest exact resume handoff: [prod-domain-move-next-session-2026-12-02.md](prod-domain-move-next-session-2026-12-02.md).

Verified environment inventory:
[prod-domain-move-environment-findings-2026-12-02.md](prod-domain-move-environment-findings-2026-12-02.md).

**Bottom line:** Pre-join SQL done through item 5 (`05` PASS; 1+2 via `00c`; `07`/`08`; `09` tsip_compare disabled; `00d` path check PASS 2026-11-30). Architecture: **two prod-domain websites** → `micsprod` and `ReMicsDev` on PRODSQL; each loads **only its own** RelInbox; compare jobs ready but disabled. Domain join not started. A1 passed. Final post-correction A2 passed 32/32 on 2026-12-03 with GPO versions 4/4. A3 evidence was copied and verified. A4 production DNS/DC reachability passed 13/13 without changing NIC DNS. Resume at A5; cutover remains **NO-GO**.

## Target shape (clarified 2026-11-27)

| Piece | Role |
|-------|------|
| `micsprod` + `.104` website | Live production MICS; `ProcessTSFile` / AllInOne when enabled |
| `ReMicsDev` + `IIS-REMICS-PROD` website | remicsdev after cutover; **`ReMics ProcessTSFile`** + **`ReMics ProcessESFileSQL`** → RelInbox on that box only |
| TSIP dual-run + compare jobs | **Every TSIP runs against both `micsprod` and `ReMicsDev`**; capture + nightly compare jobs (`tsip_compare` / plan §9). Separate from RelInbox loaders. Create disabled before cutover; enable when both sites are writing studies. |
| `REMICS_DEV` / `ReMicsProd` / `ProcessTSFileSQL` | Dev/LAML only after cutover; **not** how the moved site loads TS |

## How far along

| Area | Progress | Notes |
|------|----------|-------|
| DC Phase 0 / RelInbox 1–5 / item 7 / GPO | Done | |
| `ReMicsDev` clone+overlay | Done | Queues empty |
| `05` proc + ES job + AllInOne cleanup | Done | `overall=PASS` |
| `ReMics ProcessESFileSQL` | Done disabled | RelInbox → `ReMicsDev` |
| `ReMics ProcessTSFile` | Done disabled (2026-11-30) | [`00c`](sql/remicsdev-build/00c_VerifyItems1and2_ProcessTSFile.sql) `overall=PASS`: enabled=0, 8 steps on `ReMicsDev`, RelInbox UNC, no foreign paths |
| LAML on `ReMicsDev` | Done disabled (2026-11-30) | [`08`](sql/remicsdev-build/08_ReMicsLaml.sql) after CREATE-first fix |
| remicsdev-only TS procs (`07`) | Done | Already present via overlay |
| Compare (`tsip_compare`) jobs | Done disabled (2026-11-30) | [`09`](sql/remicsdev-build/09_TsipCompare.sql) applied: schema/tables/procs + Capture/Nightly jobs created; enable after dual-run |
| `web.config` §7 table | Documented | Apply only at cutover; no domain auto-detect |
| Item 11 | Open | Local admin / password store / Cursor/profile backup / snapshot owner |
| Explicit operator runbook | A1+A2 PASS (2026-12-02) | [`prod-domain-move-cutover-runbook.md`](prod-domain-move-cutover-runbook.md); use the [digital cutover sheet](prod-domain-move-cutover-sheet.md) for current progress |
| Join + cutover | Not started | |

## Phase A evidence — 2026-12-02

- **A1 PASS:** restricted evidence root
  `E:\DomainMoveEvidence\20261202-1211`; stable pointer
  `E:\DomainMoveEvidence\CURRENT.txt`.
- **A2 PASS:** read-only verification ran elevated on production DC
  `WIN-BICBDCV88UR` under `CLOUDMICSPROD\jscott`.
- Production domain and Windows Server 2012 R2 DC identity passed.
- `jscott` is enabled and an effective Domain Admin.
- `IISReMicsSer` is enabled and available, has the expected SID, uses
  password-never-expires, belongs only to Domain Users, and has no privileged
  memberships.
- Exactly one enabled `IIS-REMICS-PROD` computer exists under `OU=MICS IIS`;
  its blank `DNSHostName` is expected before the join.
- `MICS IIS Server Rights` is enabled; computer AD/SYSVOL versions are both 3;
  it has one enabled link to `MICS IIS`, no WMI filter, and Authenticated Users
  has Apply permission.
- `remicsdev.cloudmicsprod.ca` resolves only to `10.0.0.39`.
- SYSVOL, NETLOGON, and DCDIAG Advertising/SysVolCheck/NetLogons passed.
- The production domain has one DC, so partner replication is not applicable.
  The first script's `repadmin` exit 234 was reviewed as a script false failure,
  and the script was corrected for single-DC domains.
- Reviewed evidence:
  `E:\DomainMoveEvidence\20261202-1211\A2-ProdDomainObjects-20261202-125113-reviewed.txt`.
- **A3 PASS (2026-12-03):**
  server 39's effective User Rights Assignment was
  exported to `server39-before-secpol.inf` at 13:13 EST. DC backup ID
  `19408a66-cb27-48c6-ad1e-f6587f188d7f` and HTML/XML/live-template capture
  completed at 13:23 EST. Review found five preservation warnings: the current
  GPO omits one or more of LOCAL SERVICE (`S-1-5-19`), NETWORK SERVICE
  (`S-1-5-20`), SERVICE (`S-1-5-6`), and IIS_IUSRS (`S-1-5-32-568`) from every
  configured right. Because those lists replace rather than merge with
  effective assignments, A3 remains NO-GO. Full DC artifact ZIP
  `ReMics-A3-20261202-132108.zip` is preserved in restricted evidence (23,524
  bytes, 13 readable entries, SHA-256
  `04FB8384A8C47589DFA4DDAD6CDCEB2E2CECC7532E26A27A2503F7C32BCD8854`);
  the standalone and backup template copies match. The corrected INF was
  imported through GPMC at 16:53 EST. Post-import A3 inspection at 17:20 EST
  passed `20/20`, with no reviews/failures, AD/SYSVOL computer versions 4/4,
  and corrected backup ID `04e0190f-306b-4173-b4a7-872b9a2b0c82`. The
  corrected backup and source INF were copied unzipped into restricted evidence
  and verified. Standalone and backup templates matched. Final A2 then passed
  `32/32`, with no reviews/failures and versions 4/4; evidence:
  `A2-ProdDomainObjects-20261203-131316.txt`, SHA-256
  `352958C7FB34FDE42F032B78EDBED81ABB94CCB5E4E52E1A5149B5F6AE455EA6`.
  Do not repeat A2/A3 unless a relevant production-domain object changes.

## Findings (unchanged substance)

- PRODSQL 2014 SP3; collation match; 1433 prod→dev failed; `FCSA Mail Profile` only; no pool login yet.
- `05` fixed `user_schema`, billing, AssignReleaseType, `build_mail_attachments`; ES job + AllInOne RelInbox OK.
- `web.config` is static; cutover edit + DSN + pool in one window.

## What remains before cutover

| # | Item | Notes |
|---|------|-------|
| 1 | **Create disabled `ReMics ProcessTSFile`** | **Done** — `00c` PASS 2026-11-30 (`enabled=0`, 8 steps, RelInbox, no foreign paths). |
| 2 | **Verify TS load objects in `ReMicsDev`** | **Done** — `00c` PASS 2026-11-30 (`ts_objects_ok=9`, missing=0). |
| 3 | **Remicsdev-only procs (`07`)** | **Done** — all present (2026-11-30). |
| 3b | **LAML port (`08`)** | **Done** disabled (2026-11-30) after CREATE-first fix. Do not enable. |
| 4 | **Draft/create disabled TSIP dual-run compare jobs** | **Done** — `09` applied 2026-11-30 (all present/created). Leave jobs disabled until dual-run. |
| 5 | **Confirm no `cloudmicsdev` paths on `ReMics*` jobs** | **Done** — `00d` PASS 2026-11-30 (8/8 jobs, 0 foreign, RelInbox OK; Email Queue path-guard tokens excluded). |
| 6 | **Item 11** | Actual local-admin RDP/console recovery; password store off this profile; Cursor/profile backup; snapshot owner. |
| 7 | **Cutover paper** | Use the [explicit runbook](prod-domain-move-cutover-runbook.md). Reverify DC/GPO, settle all config values, pre-stage pool SQL login, rehearse final refresh, and assign rollback owners. |
| 8 | **Optional: `.104` RelInbox** | Only if enabling production AllInOne. |
| 9 | **Optional: re-run `00b`** | After TS job exists. |

**Do not before cutover:** enable import/mail/reconcile jobs; create `AlertMailProfile`; create pool SQL login; flip live `web.config`/DSN; depend on `ProcessTSFileSQL` on `REMICS_DEV` for the moved site.

## Must wait for cutover

Join → pool login + grants → live config/DSN → re-ACL Updates → final data refresh → steps 8–10 (Reconcile, AlertMailProfile, enable **both** `ReMics ProcessESFileSQL` and `ReMics ProcessTSFile` after one Transfer each) → enable compare jobs when ready.

## Verify scripts

| Script | Purpose |
|--------|---------|
| [`00_VerifyReMicsDevPrep.sql`](sql/remicsdev-build/00_VerifyReMicsDevPrep.sql) | Clone/overlay |
| [`00b_VerifyRemainingPrep.sql`](sql/remicsdev-build/00b_VerifyRemainingPrep.sql) | Remaining checklist |
| [`00c_VerifyItems1and2_ProcessTSFile.sql`](sql/remicsdev-build/00c_VerifyItems1and2_ProcessTSFile.sql) | Items 1+2 — `PASS` 2026-11-30 |
| [`00d_VerifyItem5_ReMicsJobPaths.sql`](sql/remicsdev-build/00d_VerifyItem5_ReMicsJobPaths.sql) | Item 5 — `PASS` 2026-11-30 |
| [`05_FixOutstandingPrep.sql`](sql/remicsdev-build/05_FixOutstandingPrep.sql) | Applied `PASS` 2026-11-27 (ES + procs) |
