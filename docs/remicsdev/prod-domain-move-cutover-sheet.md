# Production-domain move — digital cutover sheet

Status: **PRE-CUTOVER — DO NOT JOIN**

Print this sheet immediately before the approved maintenance window. Use the
[operator runbook](prod-domain-move-cutover-runbook.md) for commands and expected
results. Do not record passwords, keys, or other secrets here.

Verified environment inventory:
[prod-domain-move-environment-findings-2026-12-02.md](prod-domain-move-environment-findings-2026-12-02.md).

## Fixed target information

- Server: `IIS-REMICS-PROD` (`10.0.0.39`)
- Current domain: `cloudmicsdev.ca`
- Target domain: `cloudmicsprod.ca` (`CLOUDMICSPROD`)
- Production DC/DNS: `WIN-BICBDCV88UR` (`10.0.0.85`, Windows Server 2012)
- Production SQL: `WIN-P1HBPCLS6V4\PRODSQL`
- Target database: `ReMicsDev`
- Evidence base: `E:\DomainMoveEvidence`
- Current evidence root: `E:\DomainMoveEvidence\20261202-1211`
- Evidence pointer: `E:\DomainMoveEvidence\CURRENT.txt`

## Phase A preparation record

- [x] **A1 — Restricted evidence folder**
  - Completed: `2026-12-02 12:11 EST`
  - Host: `IIS-ReMics-Prod`
  - Operator: `CLOUDMICSDEV\jscott`
  - Base ACL inheritance disabled.
  - Full control limited to SYSTEM, local Administrators, and the named operator.
  - Timestamped folder inherits only those permissions.
  - Verified from Cursor on server 39: `2026-12-02`
- [x] **A2 — Production-domain objects reverified**
  - Initial run completed and reviewed: `2026-12-02 13:11 EST`
  - DC: `WIN-BICBDCV88UR` (`Windows Server 2012 R2`, `10.0.0.85`)
  - Operator: `CLOUDMICSPROD\jscott`; enabled Domain Admin.
  - `IISReMicsSer`: enabled, available, password-never-expires, expected SID,
    Domain Users only, and no privileged memberships.
  - Exactly one enabled `IIS-REMICS-PROD` computer object under `OU=MICS IIS`.
  - GPO identity, status, AD/SYSVOL version 3, sole OU link, no WMI filter,
    and Authenticated Users apply permission verified.
  - DNS, SYSVOL, NETLOGON, and DCDIAG core tests passed.
  - This is a single-DC domain; partner replication is not applicable.
    Original `repadmin` exit 234 was reviewed as a script false failure.
  - Initial evidence: `A2-ProdDomainObjects-20261202-125113-reviewed.txt`.
  - Final post-A3-correction run completed and reviewed:
    `2026-12-03 13:13 EST`; `PASS=32 REVIEW=0 FAIL=0`,
    `OVERALL=PASS`; GPO `DSVersion=4`, `SysvolVersion=4`.
  - Final evidence: `A2-ProdDomainObjects-20261203-131316.txt`;
    SHA-256
    `352958C7FB34FDE42F032B78EDBED81ABB94CCB5E4E52E1A5149B5F6AE455EA6`.
  - **FINAL:** Do not repeat A2 unless an AD, DNS, GPO, DC-health, service
    account, computer-account, or OU/link change invalidates this evidence.
- [x] **A3 — GPO backed up, corrected, and inspected — PASS**
  - Server-39 effective User Rights Assignment exported:
    `server39-before-secpol.inf` (`2026-12-02 13:13 EST`).
  - DC backup completed: `2026-12-02 13:23 EST`; backup ID
    `19408a66-cb27-48c6-ad1e-f6587f188d7f`.
  - GPO AD/SYSVOL computer versions both 3.
  - Live `GptTmpl.inf` SHA-256:
    `8175BF45F0461D2E79409A95B4A64ADB32A789D371ADFE1F6CF68EA338A84A81`.
  - Live `GPT.ini` SHA-256:
    `A97D6B04C2ABEB02C6F1456B8602C521C5684875731FF7ABAC94F5C6C1C662B9`.
  - Review result: five preservation warnings. The GPO omits one or more of
    LOCAL SERVICE, NETWORK SERVICE, SERVICE, and IIS_IUSRS from each configured
    right. Those GPO lists replace rather than merge with effective assignments.
  - Complete DC artifact ZIP copied into restricted evidence and verified:
    `ReMics-A3-20261202-132108.zip`, 23,524 bytes, 13 entries, SHA-256
    `04FB8384A8C47589DFA4DDAD6CDCEB2E2CECC7532E26A27A2503F7C32BCD8854`.
    Every entry was readable and the standalone and backup `GptTmpl.inf`
    copies matched.
  - Corrected template generated read-only on the DC at `2026-12-02 14:40 EST`;
    `READY_FOR_GPMC_IMPORT=True`, SHA-256
    `DE7E39301E403A7F044D3FFD30D48942E429DCF6664EEFD3A431D46FDDD07D87`.
  - At `2026-12-02 16:37 EST`, **Import Policy** was not visible in the
    operator's Windows Server 2012 console. No import or GPO change was made.
    Confirm the Group Policy Management Editor window/node and Security
    Configuration Editor availability before choosing another method.
  - At `2026-12-02 16:53 EST`, the corrected INF was imported through Group
    Policy Management Editor's **Security Settings → Import Policy** command.
  - Post-import A3 inspection completed at `2026-12-02 17:20 EST`:
    `PASS=20 REVIEW=0 FAIL=0`, AD/SYSVOL computer versions both 4, corrected
    GPO backup ID `04e0190f-306b-4173-b4a7-872b9a2b0c82`, all five intended
    rights and preservation lists passed.
  - Corrected backup copied unzipped to
    `E:\DomainMoveEvidence\ReMics-A3\20261202-171808`; all eight files are
    readable. Standalone and backup `GptTmpl.inf` copies are byte-identical,
    SHA-256
    `3E15B88A6D12199848C6F607C5543E3F8DEA43F3F85C18C1BE04D551D774F07D`.
    `GPT.ini` SHA-256 is
    `24AA6E8D61C1E0CEBF8A21AE277F5E3C31658788ED2807C9CA6BDB7D9BB7842E`.
  - Corrected source INF copied to
    `E:\DomainMoveEvidence\ReMics-A3-Correction\20261202-143913`;
    SHA-256
    `DE7E39301E403A7F044D3FFD30D48942E429DCF6664EEFD3A431D46FDDD07D87`.
  - Both copied folders retain the restricted evidence ACL.
  - Final post-correction A2 passed on `2026-12-03`; see the final A2 evidence
    above.
  - Evidence summary: `A3-backup-inspection-20261202-132338.txt`.
  - Do not regenerate/re-import the policy or rerun A2/A3 unless a relevant
    production-domain object changes.
- [x] **A4 — Production DNS and AD reachability verified from server 39**
  - Completed: `2026-12-03 13:39 EST`.
  - Direct production DNS lookup passed for `cloudmicsprod.ca`.
  - LDAP SRV target:
    `win-bicbdcv88ur.cloudmicsprod.ca`.
  - `remicsdev.cloudmicsprod.ca` resolved only to `10.0.0.39`.
  - TCP ports 53, 88, 135, 389, 445, 464, and 3268 passed to `10.0.0.85`.
  - Server remained joined to `cloudmicsdev.ca`; NIC DNS remained unchanged at
    `10.0.0.131`.
  - Windows time was synchronized with no warning.
  - Result: `PASS=13 FAIL=0`, `OVERALL=PASS`.
  - Evidence: `A4-ProductionReachability-20261203-133902.txt`; SHA-256
    `46C8CA0CC2E7E7AFBB81D0DCBCE11E107FF7CDAFF07B2AF542E91E37F8D4F76E`.
  - Raw evidence: `server39-ipconfig-before.txt` and
    `server39-time-before.txt`.
- [x] **A5 — Local recovery login proven through the real recovery path —
  COMPLETE BY OPERATOR ACCEPTANCE**
  - Actual RDP login as `IIS-REMICS-PROD\Administrator` succeeded on
    `2026-12-03` using the existing local credential.
  - The built-in RID-500 account is enabled and is a local Administrator.
  - `IIS-REMICS-PROD\ssm-user` is also a local Administrator, but independent
    SSM recovery access has not yet been recorded.
  - `net user Administrator` reports the password expired on
    `2026-07-16`. Password reset was intentionally deferred because reliable
    manual entry of a long password in the non-pasteable Windows Security field
    was not practical for the operator.
  - Path-access and IIS Manager checks have not yet been recorded.
  - On `2026-12-03`, the operator accepted the successful real RDP login as
    sufficient proof for A5 and moved password rotation to post-cutover A16.
    Do not record any password.
- [x] **A6 — Cursor and current Windows profile preservation — WAIVED**
  - Focused production-domain move documentation and verification scripts
    committed through `cc57eef` and pushed to
    `origin/cursor/fcsa-static-site` on `2026-12-03`.
  - Restricted destination created:
    `E:\DomainMoveEvidence\20261202-1211\A6-CursorProfileBackup-20261203`.
    ACL is limited to SYSTEM, local Administrators, and
    `CLOUDMICSDEV\jscott`.
  - Cursor profile export and final closed-Cursor folder copies were not
    achieved; all available routes were reported failed by the operator.
  - The destination remains empty and no `.code-profile` file was found.
  - Risk accepted on `2026-12-03`: repository history is the durable fallback.
    Preserve the old `C:\Users\jscott` profile through post-cutover acceptance.
- [x] **A7 — IIS/server configuration exported — PASS**
  - Completed elevated on `IIS-REMICS-PROD`:
    `2026-12-03 14:59 EST`.
  - Restricted evidence:
    `E:\DomainMoveEvidence\20261202-1211\A7-ServerConfig-20261203-145917`.
  - IIS backup: `BeforeProdDomainMove-20261203-145917`.
  - Captured IIS sites, application pools, bindings, scheduled task XML/state,
    SMB shares/access, both ODBC registry branches, DSN inventory, and live
    `web.config.before`.
  - `Remicsdev Update Queue Local` was confirmed `Disabled`.
  - `remicsdev` System DSN inventory: 64-bit present (one); 32-bit absent.
  - Evidence contains 18 files, with 17 artifact hashes in `A7-sha256.txt`.
    ACL is restricted to SYSTEM, local Administrators, and
    `CLOUDMICSDEV\jscott`.
  - Reusable capture script:
    `scripts/Export-ProdDomainMoveA7.ps1`.
- [x] **A8 — ACL export and post-join matrix approval — PASS**
  - Read-only export completed elevated on `IIS-REMICS-PROD`:
    `2026-12-03 15:30 EST`.
  - Restricted evidence:
    `E:\DomainMoveEvidence\20261202-1211\A8-Acls-20261203-153030`.
  - All six paths were present; all recursive `icacls /save` operations passed.
    Evidence contains 20 files and 19 artifact hashes.
  - No permission-changing command was used.
  - Proposed matrix:
    [prod-domain-move-a8-acl-matrix.md](prod-domain-move-a8-acl-matrix.md).
  - Matrix approved by the operator on `2026-12-03 15:48 EST`.
  - The approved matrix remains unapplied. Do not apply it before the join.
- [x] **A9 — Scheduled task confirmed disabled — PASS**
  - Read-only verification completed elevated on `IIS-REMICS-PROD`:
    `2026-12-03 16:04 EST`.
  - Restricted evidence:
    `E:\DomainMoveEvidence\20261202-1211\A9-TaskState-20261203-160404`.
  - `\Remicsdev\Remicsdev Update Queue Local`: `State=Disabled`,
    `Enabled=False`, `LogonType=Password`, `RunLevel=Limited`.
  - No task mutation command was used. Six evidence files were written, with
    five artifact hashes.
  - Reusable assertion script: `scripts/Test-ProdDomainMoveA9.ps1`.
- [x] **A10 — Read-only SQL verification rerun and saved — PASS**
  - Attempted from server 39 on `2026-12-03 16:36 EST`.
  - Short-name DNS remained unavailable under the unchanged development DNS.
  - `sqlcmd` reached `10.0.0.253\PRODSQL`, but SQL Server rejected
    `CLOUDMICSDEV\jscott` as an untrusted-domain Windows login.
  - No SQL batch executed and no SQL state changed.
  - Evidence:
    `E:\DomainMoveEvidence\20261202-1211\A10-ConnectionAttempt-20261203-163654.txt`.
  - Run
    `docs\remicsdev\sql\remicsdev-build\00e_A10_AllInOneMessages.sql`
    locally on PRODSQL under an authorized `CLOUDMICSPROD` identity.
  - Copy the complete `A10_COPY_START` through `A10_COPY_END` block from the
    SSMS Messages tab into chat for verification, then preserve it in
    restricted evidence.
  - Manual PRODSQL rerun completed `2026-12-03 17:20 EST`:
    `pass=24 review=8 fail=0`, `OVERALL=PASS`.
  - The eight reviews were accepted: five expected `xp_cmdshell` file helpers,
    harmless `AssignReleaseType` comment text, deferred `AlertMailProfile`, and
    the production pool login intentionally deferred to A11.
  - Final evidence:
    `E:\DomainMoveEvidence\20261202-1211\A10-ManualRun-20261203-172024-PASS.txt`.
- [x] **A11 — Production pool SQL login staged and tested — PASS**
  - Idempotent SQL Server 2014 script:
    `docs\remicsdev\sql\remicsdev-build\10_A11_StagePoolLogin.sql`.
  - First run with `@Apply = 0`; copy the complete A11 Messages block into chat
    for review.
  - After approval, set `@Apply = 1`. The script creates/enables only
    `CLOUDMICSPROD\IISReMicsSer`, maps it only in `ReMicsDev`, applies the
    established UseDbAuth roles/grants, and rejects any explicit mapping in
    `micsprod` or another database.
  - `EXECUTE AS LOGIN` tests reads, required functions, `getnextsession`, and
    scratch DDL. Procedure and DDL tests run inside a transaction that is
    rolled back; the script verifies no scratch table remains.
  - Dry run passed on PRODSQL at `2026-12-03 17:27 EST`:
    `pass=7 review=2 fail=0`, `OVERALL=DRY_RUN_PASS`.
  - The two reviews were expected: login absent before APPLY and no changes in
    dry-run mode. APPLY is approved.
  - Dry-run evidence:
    `E:\DomainMoveEvidence\20261202-1211\A11-DryRun-20261203-172704-PASS.txt`.
  - First APPLY attempt reached the identity test but hit Msg 15199 because
    the script switched to `master` before `REVERT`.
  - Corrected: `REVERT` now runs in `ReMicsDev`, where `EXECUTE AS LOGIN`
    began, before returning to `master`. The corrected ordering passed a full
    development identity/function/procedure/transactional-DDL test.
  - Close the original PRODSQL query connection before rerunning so no
    session-scoped impersonation remains. The APPLY is idempotent.
  - Attempt evidence:
    `E:\DomainMoveEvidence\20261202-1211\A11-ApplyAttempt-20261203-172900-REVERT-ERROR.txt`.
  - Corrected idempotent APPLY passed on PRODSQL at
    `2026-12-03 17:47 EST`: `pass=19 review=0 fail=0`, `OVERALL=PASS`.
  - Login is enabled with the A2-verified SID and `ReMicsDev` default database;
    fixed-server-role membership is public only.
  - User exists only in `ReMicsDev`, with the established UseDbAuth roles and
    grants; no explicit mapping exists in `micsprod` or another database.
  - `EXECUTE AS LOGIN` read, function, procedure, and transactional scratch-DDL
    tests passed. The transaction rolled back and no scratch table remains.
  - Final evidence:
    `E:\DomainMoveEvidence\20261202-1211\A11-Apply-20261203-174702-PASS.txt`.
- [ ] **A12 — Every cutover configuration value settled — IN PROGRESS**
  - Sanitized decision sheet:
    [prod-domain-move-a12-configuration-sheet.md](prod-domain-move-a12-configuration-sheet.md).
  - SQL, DSN, app-pool, AD domain/LDAP path/bind identity, site identity,
    email redirect, and local path/queue values are settled.
  - Live-source inspection confirmed that several legacy cross-environment
    URLs are active. No tested replacement resolves to a working MICS site, so
    the five legacy values will remain unchanged and their dependent
    alternate-site/navigation/release features are out of scope during
    stabilization.
  - Pending: credentialed LDAP bind/search PASS, named secure-store entry
    retrievable outside the old profile, and final sanitized-sheet approval.
  - No live DSN, `web.config`, or app-pool value changes during A12.
- [ ] **A13 — Final data refresh rehearsed, timed, and reconciled**
- [ ] **A14 — Hard-freeze and quiescence checks rehearsed**
- [ ] **A15 — Rollback actions, boundaries, and owners completed**
- [ ] **A16 — POST-CUTOVER: local Administrator password rotated and tested**
  - This is an end-of-project stabilization task, not a pre-cutover Phase A
    gate.
  - Set a new password through an approved secure method, store it in the
    approved password store, and prove a new RDP login before closing the
    project. Do not record the password in project files or evidence.
- [ ] **A17 — POST-CUTOVER: production service-account password rotated and tested**
  - Rotate `CLOUDMICSPROD\IISReMicsSer` after stabilization; update the IIS
    pool, LDAP settings, and any deliberately recreated task in one controlled
    change.
  - Verify pool startup, LDAP login/search, SQL access, filesystem access, and
    applicable task state. Store no password in project files or evidence.

## Named owners and contacts

- Go/no-go owner: ______________________________
- Operator at server 39: _______________________
- Production AD/DNS owner: _____________________
- Old-domain recovery owner: ___________________
- AWS snapshot/restore owner: __________________
- SQL owner: ___________________________________
- Business acceptance owner: ___________________
- Backup contact(s): ___________________________

## Maintenance-window record

- Approved date: _______________________________
- Maintenance start: ___________________________
- Rollback deadline: ___________________________
- Change-log location: _________________________
- Final source high-water mark: ________________
- Final snapshot ID/time: ______________________
- Technical acceptance: ________________________
- Business acceptance: _________________________
- Maintenance ended: ___________________________

## Go/no-go

- [ ] Every pre-cutover item A1–A15 is complete or explicitly waived. A16 and
  A17 are post-cutover and are not part of this gate.
- [ ] Every Phase B gate in the runbook is checked.
- [ ] Named owners and reachable backup contacts are recorded.
- [ ] Evidence root still exists and is accessible through `CURRENT.txt`.
- [ ] Final decision: **GO**

Decision owner: ____________________  Time: ____________________
