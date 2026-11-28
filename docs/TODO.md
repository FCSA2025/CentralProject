# CentralProject — TODO

Tracked documentation, investigation, and implementation work. Update as items complete or priorities change.

**Last updated:** 2026-11-27

## Active — Move IIS-REMICS-PROD to cloudmicsprod (pre-join)

- [x] **DC Phase 0** (AD / GPO / DNS) — 2026-11-23 on `WIN-BICBDCV88UR`.
- [x] **`ReMicsDev` clone+overlay on PRODSQL** — verified `LIKELY_CLONE_PLUS_OVERLAY` 2026-11-27 ([`00_Verify…`](remicsdev/sql/remicsdev-build/00_VerifyReMicsDevPrep.sql)).
- [x] **RelInbox Phases 1–5** on remicsdev — Transfer → RelInbox; classic jobs still disabled until step 10.
- [x] **Prep item 7** — other IIS sites closed (remicsdev only).
- [x] **`05_FixOutstandingPrep.sql` APPLY** — 2026-11-27 `overall=PASS` (procs + disabled `ReMics ProcessESFileSQL` + AllInOne RelInbox).
- [x] **`web.config` before/after + no domain auto-detect** — [prod-domain-move.md](remicsdev/prod-domain-move.md) §7; cutover-only.
- [x] **Architecture clarify** — two prod websites → `micsprod` + `ReMicsDev`; own RelInbox only; compare jobs; `ReMics ProcessTSFile` **required** (not REMICS_DEV after cutover).
- [ ] **Before cutover:** create disabled `ReMics ProcessTSFile`; verify TS objects in `ReMicsDev`; draft disabled **TSIP dual-run compare** jobs (every TSIP on both DBs); item 11; DNS/password-store paper.
- [ ] **Join / cutover** — pool login, live config/DSN, steps 8–10 (enable both ReMics ES+TS jobs).
- Status: [prod-domain-move-status-2026-11-27.md](remicsdev/prod-domain-move-status-2026-11-27.md).

## Active — ISED earth-station PDF from TAFL (pick up later)

- [ ] **Automate the ES PDF from `TAFL_LTAF_Satellite.csv`.** Chain the existing `ISEDESInfo` steps and pause only for a new satellite type, a new member who must be linked to an existing operator, or a new antenna model. Note: [ISED26CES-S26C.md](remicsdev/ised/ISED26CES-S26C.md). Source: `D:\inetpub\remicsdev\mics\ISEDESInfo\`.
- [ ] **Receive rows must carry `SatelliteName`.** The current receive insert into `ISEDMerged` omits it, so `BuildAnte` prints `UNKNOWN` on a receive-only antenna. The S26C PDF has a real name on all 289 of those antennas.
- [ ] **Blank satellite names.** ISED column 47 is the only source. Repeat blanks: `UNKNOWN` once its type is set (S25B–S26A), and Yellowknife OneWeb (62.44133333°N, 114.47633333°W) as `ONEWEB-LEO1`. Do not stop the run for those. A name that is neither of those still needs a type once.
- [ ] **Production posting stays deliberate.** The import database can be updated by the chain. Production still gets the `CE` delete, the operator SDF, and the PDF post.

## Active — TSIP rain-cell distance (production push later)

- [ ] **Push build `261103-1533` to the 2012 server.** Intended, not done. That server still runs `230502-1201` and still stops on a level hop. This host’s `D:\prod\bin\TpRunTsip.exe` is a different binary (`260506-1423`); do not copy `D:\develbat` over it as the deploy. Take `_Utillib.dll` and `_Auxlib.dll` from `D:\develbat` with the exe. Note: [tsip-raincell-evdisttu-2026-11-03.md](remicsdev/tsip-raincell-evdisttu-2026-11-03.md). Rollback of the dev exe: `scripts/Restore-TpRunTsipRainCell.ps1`.
- [ ] **Al Moreno has not yet confirmed the zero-sine treatment.** He agrees no distance ceiling is needed. He asked whether a zero sine should store 0.1 km. The code keeps the geometric distance instead (Drumquin’s earth-to-satellite ray stays 268.91 km; the hop stores 7,378.34 km). Confirm that with him before the push if his sign-off is required.
- [x] **Both PDF files completed with no errors.** `LEO_TEV_ON` (300 km, 23 min, six cases) and `LEO_TEV_QC` (receive 200 km, 8 min, the same six cases). Reports: [dev-run-2026-11-03](remicsdev/ESFileTISPERRROR/dev-run-2026-11-03/), [dev-run-2026-11-05](remicsdev/ESFileTISPERRROR/dev-run-2026-11-05/).
- [x] **Evening production errors are the same bug.** `=GLWOB544` and `=RCTL6275` die on parameter 44 (`tvdistes`) after Richard shortened receive precip. Drumquin died on parameter 47 (`evdisttu`). The guard covers both. Logs: [MoreErrors](remicsdev/ESFileTISPERRROR/MoreErrors/).
- [x] **2026-11-11: the zero look angle is the service arc.** Both PDFs put the satellite at 45°W and the arc at longitude 0, which is below the horizon at Teviotdale. Polarization `C` is legal on an earth-station file. −3 is `ODBC_EXECUTE_FAILED` from the antenna insert. Setting the arc center to `45.00` lets build `230502-1201` finish this file and changes the rain geometry to a 26.7° look. Noted in [tsip-raincell-evdisttu-2026-11-03.md](remicsdev/tsip-raincell-evdisttu-2026-11-03.md).
- [x] **2026-11-11: Peter’s borrowed arc is a different study.** Arc center `114.38`, half-width `1`, finishes on the old program and aims Teviotdale southwest (azimuth 223°) instead of at the filed 45°W (azimuth 135°). Cases can drop out and new ones can appear. Same note.

## Active — Combined TS+ES CASEDET (paused 2026-10-27)

- [ ] **Two production CASEDET files vs one local file** — Handoff: [tsip-combined-casedet-2026-10-27.md](remicsdev/tsip-combined-casedet-2026-10-27.md). The filename-preserving fix is deployed to `D:\develbat\TpRunTsip.exe` only (2026-10-28). Combined run keeps `HILO`, `ORBIT`, and `CASESUM`; `CASEDET` is still one file and holds the last study. The 2014 server still has two physical `CASEDET` files, example `tsip_tcomm260111g_es.CASEDET`. Rollback: [tsip-combined-casedet-rollback-test.md](remicsdev/tsip-combined-casedet-rollback-test.md).

## Active — Inbound IMAP mail store (demo)

- [ ] **Inbound IMAP mail store (demo)** — Plan: `.cursor/plans/inbound_imap_mail_store_c0b91763.plan.md` (poll `jscott@fcsa.ca`, store for analysis/classification). Unshelved 2026-09-21. Phase 0 Basic Auth **rejected**. **Phase 0b:** XOAUTH2 client credentials — setup [inbound-imap-xoauth2-setup.md](remicsdev/inbound-imap-xoauth2-setup.md), probe `scripts/Probe-RemicsInboundImapXoauth2.ps1`. Needs Entra app (`IMAP.AccessAsApp`) + Exchange `New-ServicePrincipal` + mailbox FullAccess on `jscott@fcsa.ca`.

- [x] **Bill report-table SQL disabled** — `mOutputToReportsTable = false` + guards on `InsertFinalMD5allRunsandReports()` / `WriteRunReportToDbTable()`; deployed `TpRunTsip.exe` 2026-06-24 (jobs 139–140 verified)
- [x] **TSIP batch success popups removed** — `mics\Ttsipmenu\tsipBatch.aspx` (server only; status bar message instead of two alerts)
- [x] **TS import spawn (1314) + login + export truncate** — Resolved 2026-06-29: GPO **MICS IIS Server Rights** for `IISReMicsSer`; local Domain Users logon rights on IIS (temporary — reverted by `gpupdate` once); `Tlogin.aspx.cs` / `TloginValidate.aspx.cs`; `ftPrint.exe` flush/close fix. See [session-2026-06-29-login-import-fixes.md](remicsdev/session-2026-06-29-login-import-fixes.md).
- [x] **Import warning popups → log-only** — `TwsTabUtil.asmx.cs` + `import.aspx`; warnings archived under `D:\MicsWebLogs\imports\` (deployed server-side 2026-06-29).
- [x] **GPO Domain Users local logon (O1)** — Retired from known-bugs 2026-09-08: not desired (no interactive user logon on IIS; batch under service accounts). Was a June 2026 login/spawn incident; not an active remicsdev product bug.
- [ ] **Batch web test suite** — Full web path: login → ASMX (`exportTable`, `importTable`, `valFile`, `tsipRun`) → archive baselines on pinned `cat` / `ecomm2602`. See [automated-testing.md](remicsdev/automated-testing.md), [test-fixtures-and-baselines.md](remicsdev/test-fixtures-and-baselines.md), [test-account-setup.md](remicsdev/test-account-setup.md).

---

## FCSA.ca static site migration (Phases 1–4 deployed)

Full plan: **[fcsa/fcsa-migration-plan.md](fcsa/fcsa-migration-plan.md)**  
MICS auth (later): **[fcsa/fcsa-mics-auth-integration.md](fcsa/fcsa-mics-auth-integration.md)**

WordPress at `fcsa.ca` **stays live** — no external DNS to this server in this plan. New static site served at **`http://<server-ip>/`** (IP default on port 80). Repo: **CentralProject** `sites/fcsa/`. **HTTP only** — SSL deferred below.

| Phase | Task | Status |
|-------|------|--------|
| **1** | WP REST inventory + mirror EN/FR; `assets-manifest.csv` | **Complete** |
| **2** | Modernize static HTML/CSS; all images; FR as-is | **Complete** |
| **3** | IIS `fcsa` site + `fcsaapp` pool; `*:80:` binding; `D:\inetpub\fcsa\` | **Complete** |
| **4** | QA — self-review on EC2 (`localhost` / server IP) | **Ready for testing** |
| **5** | MICS at hostname + auth (needs DNS later) | **Deferred** |

- [ ] **FCSA HTTPS / TLS** — certificate + bindings when ready (out of scope for static HTTP MVP)
- [ ] **FCSA DNS cutover** — point `fcsa.ca` to this server when stakeholders ready (out of scope; WordPress remains until then)
- [ ] **FCSA external testers** — open static site on server IP to users outside EC2 / beyond local review (out of scope for migration Phases 1–4)

## TSIP run archive (implement later)

Full plan: **[remicsdev/tsip-implementation-plan.md](remicsdev/tsip-implementation-plan.md)**

Phase 0 fix (exit 666) + hybrid archive (`web.tsip_run`, normalized `tt_*`/`te_*`, report line cache). Test after each phase.

- [x] **Phase 0** — Storedef block removed; deployed `D:\develbat\TpRunTsip.exe` 2026-06-24 — verified **`rctl1` / `ecomm2602`**
- [x] **Phase 1** — DDL applied on remicsdev 2026-06-17: `web.tsip_run`, parm_ts/es, 10 arc_* tables, `tsip_run_report_line`, grants — see `docs/remicsdev/sql/tsip-archive/`
- [x] **Phase 2** — `TsipRunArchive.cs` + two-phase hook in `TpRunTsip.Main()`; verified remicsdev 2026-06-25
- [x] **Phase 3** — Report line cache in `TryArchiveAfterClose` (`web.tsip_run_report_line`); verified 2026-06-25
- [ ] **Phase 4** — Web UI: users **read, print, and email** TSIP results from archived DB storage (`run_id` list/search; reassemble `tsip_run_report_line` for download/print; email attachments from cache; optional Layer 2 views). Query reference: [tsip-archive-queries.md](remicsdev/tsip-archive-queries.md)
- [ ] **Phase 5** — (Optional) Archive-aware `Tstsrp*` formatters for regen from Layer 2

---

## Disk write reduction (staged)

Full inventory: **[remicsdev/disk-writes-inventory.md](remicsdev/disk-writes-inventory.md)**  
Staged plan: **[remicsdev/disk-write-reduction-plan.md](remicsdev/disk-write-reduction-plan.md)**

Classify and eliminate unnecessary disk writes in stages. Some external apps rely on physical files — do not disable regulatory/import paths without dependency review.

- [ ] **Stage 1 — Disable debug/extractlogs bulk writes** — Comment out or gate off extractlogs/perflogs debug `StreamWriter`/`AppendAllText` in web + batch (priority: BuildSiteTables, JobSubmit submit5, TwsTsip trace, KmlUtils debug, SesUtils email debug, batch Log2/WriteToTsipLog). Smoke: login + one TSIP run on remicsdev.
- [ ] **Stage 2 — Ops audit review** — Decide which perflogs/MicsWebLogs files to keep vs move to SQL; disable remainder (keep bad-login + ErrorLog.txt).
- [ ] **Stage 3 — TSIP deliverables** — Blocked on TSIP archive Phase 4: read/print/email from `web.tsip_run_report_line`; then stop CopyToTxt and optional report file writes.
- [ ] **Stage 4 — Other user deliverables** — KML, PCN, JobSubmit stdout — per-feature design before disable.
- [ ] **Stage 5 — Regulatory / import-export** — Inventory external batch dependencies (COMS, ISED, FCC) before any comment-out.

---

First pass: **[remicsdev/batch-programs.md](remicsdev/batch-programs.md)**

- [ ] Pick tier 4 smoke candidate — `CheckMicsConfig` vs read-only TSIP skim?
- [ ] TSIP: confirm `MICSH` vs `MicsBat` authority; document `GetBinPath` override lifecycle
- [ ] Confirm how `D:\prod\bin` is populated
- [ ] Clarify `MICSH` vs `MicsBat` authority
- [x] **SQLtoFlat / Pathloss / AreaCoord / Test Def Schema retired from UI (2026-09-03)** — not needed; classic nav + ASMX stubs hide dead ends (Pathloss / Terrex / BatchApp were already unwired or deprecated)

---

## Automated testing — batch web test suite

Strategy: [remicsdev/automated-testing.md](remicsdev/automated-testing.md)  
Fixtures/baselines: [test-fixtures-and-baselines.md](remicsdev/test-fixtures-and-baselines.md)  
Test account: [test-account-setup.md](remicsdev/test-account-setup.md)  
Manual template **passed** on remicsdev (2026-06-17). TSIP CLI smoke **passed** 2026-06-30 (`ecomm2602`, run_id 6).

**Goal:** Full web path — login → four batch programs via ASMX → L0–L4 assertions with archive baselines on pinned tables.

| Phase | Task | Status | Deliverable |
|-------|------|--------|-------------|
| **1** | Playwright login + L0; `secrets.env.example`; `valFile` smoke | **Not started** | `tests/remicsdev/e2e/batch-smoke.spec.ts`, `lib/Login-MicsSession.ps1` |
| **2** | Print/import/validate round-trip on `cat` | **Not started** | `lib/Invoke-MicsAsmx.ps1`, `lib/Wait-DbLoggerJob.ps1` |
| **3** | TSIP web + archive L3 vs `baselines.yaml` | **Not started** | `lib/Compare-TsipRunArchive.ps1`, `fixtures/baselines.yaml` |
| **4** | Drift triage (WARN_DRIFT vs FAIL); second TSIP fixture | **Not started** | `lib/Test-ResultReporter.ps1`, `scripts/Update-RemicsDevTestBaselines.ps1` |
| **5** | `autotest1` account + prod baselines | **Not started** | `baselines-autotest1.yaml`, [test-account-setup.md](remicsdev/test-account-setup.md) |
| — | Orchestrator | **Not started** | `tests/remicsdev/smoke/run-all-smoke.ps1` |

---

## Documentation backlog

### fcsa.ca (public website)

| Priority | Item | Status | Notes |
|----------|------|--------|-------|
| High | [Migration plan Phases 1–4](fcsa/fcsa-migration-plan.md) | **Deployed** | Static HTTP on server IP; DNS/SSL out of scope |
| High | [MICS auth integration Phase 5](fcsa/fcsa-mics-auth-integration.md) | **Planned** | `fcsa.ca/mics`; cookie vs session; single login |
| Medium | [FCSA doc index](fcsa/README.md) | **Complete** | Quick reference |

### remicsdev (MICS)

| Priority | Item | Status | Notes |
|----------|------|--------|-------|
| High | [Source layout — where to edit code](remicsdev/source-layout.md) | **Complete** | Web vs batch; inetpub = web source; env copies |
| High | [Git/GitHub setup checklist](github-setup-checklist.md) | **Complete** | New-machine pre-flight; Credential Manager lessons |
| High | [TSIP archive queries](remicsdev/tsip-archive-queries.md) | **Complete** | SQL reference for inspecting `web.tsip_run` and related tables |
| High | [TSIP implementation plan](remicsdev/tsip-implementation-plan.md) | **Active** | Phase 0 fix + archive Phases 1–5; test per phase |
| High | [TSIP tt tables & capture](remicsdev/tsip-tt-tables.md) | **Complete** | Lifecycle mapped; superseded by archive plan for capture strategy |
| High | [Batch programs](remicsdev/batch-programs.md) | **In progress** | First analysis pass done; open questions remain |
| Medium | [Environments & URLs](remicsdev/environments-and-urls.md) | **Complete** | IIS/DNS verified; prod not on this server |
| Medium | [Database access](remicsdev/database-access.md) | **Complete** | Invoke-RemicsDevSql.ps1; schema overview |
| Medium | [Disk writes inventory](remicsdev/disk-writes-inventory.md) | **Complete** | Classified by purpose; stage column for reduction |
| Medium | [Disk write reduction plan](remicsdev/disk-write-reduction-plan.md) | **Active** | Stages 1–5; Stage 1 = next implementation step |
| High | [TS file import flow](remicsdev/ts-file-import-flow.md) | **Active** | End-to-end chain; remicsdev 1314 spawn failure documented 2026-06-26 |
| Low | Site-root sibling URL map | Not started | COMS, SQLtoFlat, etc. |

### Cross-cutting

| Item | Status |
|------|--------|
| Register next codebase in `context/codebases/` | Waiting on user |
| Auth migration planning doc | **Unblocked** — login/session doc complete |

---

## Auth change preparation (future work)

When authentication is redesigned, these are **known dependencies** on today's session model:

- [ ] Map every consumer of `Session["principalw"]` and `Session["principald"]`
- [ ] Map every consumer of `Session["s_password"]`
- [ ] Replace or preserve `FCSASESS`
- [ ] Decide fate of Forms Auth cookie `.ADAuthCookie` vs `PrefUID` / `PrefTime` / `PrefHelp`
- [ ] InProc session state — scaling / sticky session implications
- [ ] AD Membership provider vs `LogonUser` Win32 path
- [ ] FCSA Phase 5 — `fcsa.ca/mics` child app, `machineKey`, Forms `path="/"` — see [fcsa-mics-auth-integration.md](fcsa/fcsa-mics-auth-integration.md)

See [login-flow.md](remicsdev/login-flow.md).

---

## Verification scripts (existing)

| Script | Purpose |
|--------|---------|
| [scripts/verify-batch-mapping.ps1](../scripts/verify-batch-mapping.ps1) | Code batch name → `D:\develbat` file |
| [scripts/compare-batch-bins.ps1](../scripts/compare-batch-bins.ps1) | Exe presence: develbat / devel/bin / prod/bin / _bin |

---

## Completed

- [x] Infrastructure mapping — `docs/remicsdev/infrastructure-mapping.md`
- [x] Web application structure — `docs/remicsdev/web-app-structure.md`
- [x] Login flow & session model — `docs/remicsdev/login-flow.md` (source + browser validated)
- [x] Automated testing strategy — `docs/remicsdev/automated-testing.md`
- [x] IIS permissions test (GPO fix)
- [x] Authoritative `web.config` location (`mics\web.config`)
- [x] Batch programs — first pass `docs/remicsdev/batch-programs.md`
