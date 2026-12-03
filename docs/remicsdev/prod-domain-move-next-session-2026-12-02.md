# Production-domain move — A3 correction completion record

Saved 2026-12-02 at approximately 17:30 EST.

Updated 2026-12-03 after the copied evidence was verified, the final A2
post-correction run passed, A4 passed, A5 was accepted complete, A6 was
waived, and A7 through A11 passed. **Current resume point is A12. Do not repeat
A1 through A11 unless the
evidence or recorded operator decisions are invalidated by a relevant change.**

Authoritative runbook:
[prod-domain-move-cutover-runbook.md](prod-domain-move-cutover-runbook.md).

Digital cutover sheet:
[prod-domain-move-cutover-sheet.md](prod-domain-move-cutover-sheet.md).

Verified DC and server-39 inventory:
[prod-domain-move-environment-findings-2026-12-02.md](prod-domain-move-environment-findings-2026-12-02.md).

## Stop state

- **No domain join has started.**
- Server 39 remains in `cloudmicsdev.ca`.
- No `gpupdate` was run on server 39 for the production GPO.
- No live DSN, `web.config`, app-pool identity, NIC DNS, task, or job state was
  changed.
- All new `ReMics*`, LAML, mail, reconcile, and compare jobs must remain
  disabled.
- Cutover remains **NO-GO**.

## Local-Administrator transition checkpoint — 2026-12-03 18:38 EST

This file is the authoritative cross-profile handoff. Cursor chat/profile data
is not required to continue the project.

- Root-level entry point:
  `E:\AIProjects\CentralProject\RESUME-PROD-DOMAIN-MOVE.md`
- Repository: `E:\AIProjects\CentralProject`
- Branch: `cursor/fcsa-static-site`
- Current phase: A12 in progress; A1–A11 must not be repeated.
- Next command, from elevated Windows PowerShell:

  ```powershell
  Set-ExecutionPolicy Bypass -Scope Process -Force
  & 'E:\AIProjects\CentralProject\scripts\Test-ProdDomainMoveA12Ldap.ps1'
  ```

- The test prompts for `CLOUDMICSPROD\IISReMicsSer`, changes nothing in AD,
  and saves sanitized evidence under
  `E:\DomainMoveEvidence\20261202-1211`.
- The current temporary credential was confirmed by the operator but is
  intentionally absent from the repository, evidence, scripts, and Git
  history. Before abandoning the old profile, save it in an approved secure
  store that can be retrieved while logged in locally, and record only the
  secure-store entry name in the A12 decision sheet.
- Suggested secure-store entry label:
  `ReMics / cloudmicsprod / IISReMicsSer / temporary cutover`.
- Never paste the credential into a script, Markdown file, command line,
  evidence file, commit message, or future chat.
- No live DSN, `web.config`, IIS identity, task, job, NIC DNS, domain, or ACL
  change is authorized at this checkpoint.

After local login, open this file first, confirm the repository branch, resolve
`E:\DomainMoveEvidence\CURRENT.txt`, and run only the A12 LDAP test above.

## Do not start over

- **A1 is complete.** Restricted evidence root:
  `E:\DomainMoveEvidence\20261202-1211`.
- **A2 is final PASS.** The post-correction run passed all 32 checks on
  2026-12-03 and confirmed GPO versions 4/4.
- **A3 is PASS.** The correction was imported, post-import inspection passed,
  copied evidence was verified, and final A2 passed. Do not regenerate or
  re-import the corrected policy.

## Completed A1 evidence

- Stable pointer: `E:\DomainMoveEvidence\CURRENT.txt`.
- Restricted ACL verified for SYSTEM, local Administrators, and
  `CLOUDMICSDEV\jscott`.
- Digital cutover sheet records A1 PASS.

## Completed initial A2 evidence

- Initial A2 report passed 30 checks; its sole `repadmin` exit 234 was reviewed
  as a script false failure because this is a single-DC domain.
- Reviewed result:
  `E:\DomainMoveEvidence\20261202-1211\A2-ProdDomainObjects-20261202-125113-reviewed.txt`.
- Verified production DC:
  `WIN-BICBDCV88UR.cloudmicsprod.ca` (`10.0.0.85`, Windows Server 2012 R2).
- Verified `CLOUDMICSPROD\jscott`, `IISReMicsSer`, computer object and OU,
  GPO link/filtering, DNS, SYSVOL, NETLOGON, and DCDIAG core tests.
- `scripts/Test-ProdDomainMoveA2.ps1` was corrected to treat a one-DC topology
  as replication-not-applicable.

## Completed A3 work

### Baseline and original backup

- Server-39 effective rights export:
  `E:\DomainMoveEvidence\20261202-1211\server39-before-secpol.inf`.
- Original GPO backup ID:
  `19408a66-cb27-48c6-ad1e-f6587f188d7f`.
- Original artifact ZIP:
  `E:\DomainMoveEvidence\20261202-1211\ReMics-A3-20261202-132108.zip`.
- Original ZIP SHA-256:
  `04FB8384A8C47589DFA4DDAD6CDCEB2E2CECC7532E26A27A2503F7C32BCD8854`.
- All 13 original ZIP entries were readable; standalone and backup
  `GptTmpl.inf` copies matched.
- Original inspection found five preservation warnings because the direct
  SYSVOL-written lists omitted standard Windows/IIS principals.

### Corrected template and supported import

- Generator:
  `scripts/New-ProdDomainMoveA3CorrectedPolicy.ps1`.
- Generated on the DC:
  `C:\Temp\ReMics-A3-Correction\20261202-143913\Mics-IIS-Server-Rights-corrected.inf`.
- Generated INF SHA-256:
  `DE7E39301E403A7F044D3FFD30D48942E429DCF6664EEFD3A431D46FDDD07D87`.
- The corrected INF was imported at approximately 16:53 EST using the supported
  Windows Server 2012 path:
  **Group Policy Management Editor → Computer Configuration → Policies →
  Windows Settings → Security Settings → Import Policy**.
- The whole-GPO **Import Settings** wizard was explicitly cancelled and was not
  used.
- No direct SYSVOL edit was performed during correction.

### Post-import A3 verification

- Post-import inspector:
  `scripts/Backup-Inspect-ProdDomainMoveA3.ps1`.
- Completed at 17:20 EST:
  `PASS=20 REVIEW=0 FAIL=0`, `OVERALL=PASS`.
- GPO computer versions: `DSVersion=4`, `SysvolVersion=4`.
- Corrected GPO backup ID:
  `04e0190f-306b-4173-b4a7-872b9a2b0c82`.
- Corrected live `GptTmpl.inf` SHA-256:
  `3E15B88A6D12199848C6F607C5543E3F8DEA43F3F85C18C1BE04D551D774F07D`.
- Corrected live `GPT.ini` SHA-256:
  `24AA6E8D61C1E0CEBF8A21AE277F5E3C31658788ED2807C9CA6BDB7D9BB7842E`.
- All five intended rights exist.
- All five service-account SID checks passed.
- All five Windows/IIS preservation comparisons passed.
- Compact reviewed result already saved on server 39:
  `E:\DomainMoveEvidence\20261202-1211\A3-corrected-verification-20261202-172012.txt`.

## Completion update — 2026-12-03

- Corrected backup copied unzipped to
  `E:\DomainMoveEvidence\ReMics-A3\20261202-171808`.
- All eight files were readable. Standalone and backup `GptTmpl.inf` were
  byte-identical with SHA-256
  `3E15B88A6D12199848C6F607C5543E3F8DEA43F3F85C18C1BE04D551D774F07D`.
- `GPT.ini` SHA-256:
  `24AA6E8D61C1E0CEBF8A21AE277F5E3C31658788ED2807C9CA6BDB7D9BB7842E`.
- Corrected source INF copied to
  `E:\DomainMoveEvidence\ReMics-A3-Correction\20261202-143913`; its SHA-256
  matched
  `DE7E39301E403A7F044D3FFD30D48942E429DCF6664EEFD3A431D46FDDD07D87`.
- Final A2 evidence:
  `E:\DomainMoveEvidence\20261202-1211\A2-ProdDomainObjects-20261203-131316.txt`.
- Final A2 result: `PASS=32 REVIEW=0 FAIL=0`, `OVERALL=PASS`,
  `DSVersion=4`, `SysvolVersion=4`.
- Final A2 SHA-256:
  `352958C7FB34FDE42F032B78EDBED81ABB94CCB5E4E52E1A5149B5F6AE455EA6`.

## Current resume point

**A4 passed** on 2026-12-03 at 13:39 EST: 13/13 checks passed, production DNS
and required DC ports were reachable, and server 39's NIC DNS remained
unchanged at `10.0.0.131`. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A4-ProductionReachability-20261203-133902.txt`.

**A5 is complete by operator acceptance:** actual RDP login as
`IIS-REMICS-PROD\Administrator` succeeded. The expired-password condition was
deferred to post-cutover A16.

**A6 was waived by operator decision:** repository changes were pushed through
`cc57eef`, but no Cursor profile export or closed-Cursor folder backup was
achieved. Preserve the old `C:\Users\jscott` profile through acceptance.

**A7 passed:** the elevated export completed at `2026-12-03 14:59 EST`.
Evidence:
`E:\DomainMoveEvidence\20261202-1211\A7-ServerConfig-20261203-145917`.
IIS backup: `BeforeProdDomainMove-20261203-145917`. The scheduled task was
disabled; the 64-bit `remicsdev` System DSN was present and the 32-bit DSN was
absent.

**A8 export passed:** all six paths were present and all recursive ACL saves
passed without changing permissions. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A8-Acls-20261203-153030`.

The operator approved
`docs\remicsdev\prod-domain-move-a8-acl-matrix.md` at
`2026-12-03 15:48 EST`. The matrix remains unapplied and must not be applied
before the join.

**A9 passed:** the read-only assertion confirmed
`\Remicsdev\Remicsdev Update Queue Local` is disabled. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A9-TaskState-20261203-160404`.

**A10 passed:** the operator ran the all-in-one verification locally on
PRODSQL. Result: `pass=24 review=8 fail=0`, `OVERALL=PASS`. The eight reviews
were accepted as expected or deferred conditions. Final evidence:
`E:\DomainMoveEvidence\20261202-1211\A10-ManualRun-20261203-172024-PASS.txt`.

**A11 passed:** the corrected idempotent APPLY returned
`pass=19 review=0 fail=0`, `OVERALL=PASS`. The production pool login is enabled
with the verified SID, mapped only into `ReMicsDev`, has no server-role
elevation, and passed the transactional identity tests. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A11-Apply-20261203-174702-PASS.txt`.

**A12 is in progress** using
`docs\remicsdev\prod-domain-move-a12-configuration-sheet.md`. SQL, DSN, pool,
LDAP path/bind identity, site identity, email-safety, and legacy-link
disposition are recorded. Live-source inspection proved that several legacy
URL keys are active, but no tested replacement points to a working MICS site;
the five legacy cross-environment values therefore remain unchanged and their
dependent features are excluded during stabilization.

The next action is the credentialed, non-mutating LDAP bind/search:
`scripts\Test-ProdDomainMoveA12Ldap.ps1`. It prompts securely and writes only
sanitized evidence. After PASS, record only the approved password-store entry
name and confirm it is retrievable outside the old profile, then approve the
sanitized A12 sheet. Do not join the domain yet.

Post-cutover A17 now separately requires rotation of
`CLOUDMICSPROD\IISReMicsSer` and coordinated updates to IIS, LDAP settings,
and any deliberately recreated scheduled task. No password is recorded.

## Local-Administrator pickup location

After signing in locally, open:

- Project: `E:\AIProjects\CentralProject`
- Start here:
  `docs\remicsdev\prod-domain-move-next-session-2026-12-02.md`
- Current checklist:
  `docs\remicsdev\prod-domain-move-cutover-sheet.md`
- Commands and acceptance criteria:
  `docs\remicsdev\prod-domain-move-cutover-runbook.md`
- Evidence pointer: `E:\DomainMoveEvidence\CURRENT.txt`
- Current evidence root: `E:\DomainMoveEvidence\20261202-1211`
- A7 evidence:
  `E:\DomainMoveEvidence\20261202-1211\A7-ServerConfig-20261203-145917`
- A7 reusable script: `scripts\Export-ProdDomainMoveA7.ps1`
- A8 evidence:
  `E:\DomainMoveEvidence\20261202-1211\A8-Acls-20261203-153030`
- A8 matrix:
  `docs\remicsdev\prod-domain-move-a8-acl-matrix.md`
- A8 reusable export script: `scripts\Export-ProdDomainMoveA8Acls.ps1`
- A9 evidence:
  `E:\DomainMoveEvidence\20261202-1211\A9-TaskState-20261203-160404`
- A9 reusable assertion: `scripts\Test-ProdDomainMoveA9.ps1`
- A10 blocked-attempt evidence:
  `E:\DomainMoveEvidence\20261202-1211\A10-ConnectionAttempt-20261203-163654.txt`
- A10 final PASS evidence:
  `E:\DomainMoveEvidence\20261202-1211\A10-ManualRun-20261203-172024-PASS.txt`
- A11 dry-run/apply script:
  `docs\remicsdev\sql\remicsdev-build\10_A11_StagePoolLogin.sql`
- A11 dry-run PASS evidence:
  `E:\DomainMoveEvidence\20261202-1211\A11-DryRun-20261203-172704-PASS.txt`
- A11 corrected APPLY-attempt evidence:
  `E:\DomainMoveEvidence\20261202-1211\A11-ApplyAttempt-20261203-172900-REVERT-ERROR.txt`
- A11 final PASS evidence:
  `E:\DomainMoveEvidence\20261202-1211\A11-Apply-20261203-174702-PASS.txt`
- A12 decision sheet:
  `docs\remicsdev\prod-domain-move-a12-configuration-sheet.md`
- A12 LDAP test:
  `scripts\Test-ProdDomainMoveA12Ldap.ps1`

The next action is A12. Do not repeat A1–A11, change NIC DNS, join the domain, or
enable jobs/tasks unless the current evidence has been invalidated and the
runbook explicitly calls for it.

## Historical completion instructions

### 1. Preserve the corrected DC artifacts

On the production DC, in elevated Windows PowerShell:

```powershell
Add-Type -AssemblyName System.IO.Compression.FileSystem

$source = 'C:\Temp\ReMics-A3\20261202-171808'
$zip = 'C:\Temp\ReMics-A3-corrected-20261202-171808.zip'
$dest = '\\tsclient\E\DomainMoveEvidence\20261202-1211'

if (Test-Path -LiteralPath $zip) {
    throw "Stop: ZIP already exists and must be inspected instead of overwritten: $zip"
}

[IO.Compression.ZipFile]::CreateFromDirectory(
    $source,
    $zip,
    [IO.Compression.CompressionLevel]::Optimal,
    $false
)

Copy-Item -LiteralPath $zip -Destination $dest
Copy-Item -LiteralPath `
  'C:\Temp\ReMics-A3-Correction\20261202-143913\Mics-IIS-Server-Rights-corrected.inf' `
  -Destination $dest

Get-FileHash -LiteralPath $zip -Algorithm SHA256
```

If `\\tsclient\E` is unavailable, copy both files through the RDP clipboard.
Do not recreate the INF or re-import the policy.

### 2. Verify the copied evidence from server 39

Verify:

- Corrected ZIP exists and its DC/server-39 SHA-256 values match.
- Every ZIP entry is readable.
- Standalone and backup `GptTmpl.inf` copies match.
- Copied corrected INF SHA-256 is exactly
  `DE7E39301E403A7F044D3FFD30D48942E429DCF6664EEFD3A431D46FDDD07D87`.

### 3. Rerun A2 once against corrected GPO version 4

The production DC cannot access the development-domain repository. Copy the
contents of `scripts/Test-ProdDomainMoveA2.ps1` through the RDP clipboard, save
it locally on the DC as `C:\Temp\Test-ProdDomainMoveA2.ps1`, and run:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
& 'C:\Temp\Test-ProdDomainMoveA2.ps1'
```

This run may take several minutes because output is buffered until DCDIAG
finishes. Required result:

- `OVERALL=PASS`
- No `[FAIL]` lines
- No `[REVIEW]` lines
- GPO computer `DSVersion=4` and `SysvolVersion=4`

Copy the reviewed result into the current evidence root.

### 4. Close A3

Only after steps 1–3 pass:

- Mark A3 complete on the digital cutover sheet.
- Update the runbook A3 status to PASS.
- Record corrected ZIP name/hash and final A2 evidence filename.
- Continue to A4. Do not join the domain.

Completed 2026-12-03 using the verified unzipped backup and correction folders
recorded above.
