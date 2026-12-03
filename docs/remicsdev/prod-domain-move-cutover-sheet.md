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
- [ ] **A5 — Local recovery login proven through the real recovery path —
  PARTIAL / PASSWORD ISSUE DEFERRED**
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
  - Do not treat A5 as complete until a reliable current recovery credential
    and independent AWS recovery path are proven. Do not record any password.
- [ ] **A6 — Cursor and current Windows profile preserved — IN PROGRESS**
  - Focused production-domain move documentation and verification scripts
    committed as `46b39c5` and pushed to
    `origin/cursor/fcsa-static-site` on `2026-12-03`.
  - Restricted destination created:
    `E:\DomainMoveEvidence\20261202-1211\A6-CursorProfileBackup-20261203`.
    ACL is limited to SYSTEM, local Administrators, and
    `CLOUDMICSDEV\jscott`.
  - Cursor profile export is still pending because it requires the interactive
    Cursor export/save dialog; no `.code-profile` file exists in the evidence
    root yet.
  - Final closed-Cursor copies of Roaming Cursor, `.cursor`, and AgentStores
    are still pending.
- [ ] **A7 — IIS/server configuration exported**
- [ ] **A8 — Current ACLs exported and post-join ACL matrix approved**
- [ ] **A9 — Scheduled task confirmed disabled**
- [ ] **A10 — Read-only SQL verification rerun and saved**
- [ ] **A11 — Production pool SQL login staged and tested**
- [ ] **A12 — Every cutover configuration value settled**
- [ ] **A13 — Final data refresh rehearsed, timed, and reconciled**
- [ ] **A14 — Hard-freeze and quiescence checks rehearsed**
- [ ] **A15 — Rollback actions, boundaries, and owners completed**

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

- [ ] Every Phase A item above is complete.
- [ ] Every Phase B gate in the runbook is checked.
- [ ] Named owners and reachable backup contacts are recorded.
- [ ] Evidence root still exists and is accessible through `CURRENT.txt`.
- [ ] Final decision: **GO**

Decision owner: ____________________  Time: ____________________
