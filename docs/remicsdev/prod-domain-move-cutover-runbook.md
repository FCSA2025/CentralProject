# ReMics production-domain move — explicit cutover runbook

Status: **PRE-CUTOVER REVIEW — DO NOT JOIN YET**
Target server: `IIS-REMICS-PROD` (`10.0.0.39`, currently `cloudmicsdev.ca`)
Target domain: `cloudmicsprod.ca` (`CLOUDMICSPROD`)
Production DC/DNS: `WIN-BICBDCV88UR` (`10.0.0.85`, Windows Server 2012)
Production SQL: `WIN-P1HBPCLS6V4\PRODSQL` (SQL Server 2014)
Target database: `ReMicsDev`

This is the operator runbook. Historical investigation and design detail remain in:

- [prod-domain-move.md](prod-domain-move.md)
- [prod-domain-move-plan.md](prod-domain-move-plan.md)
- [prod-domain-move-status-2026-11-27.md](prod-domain-move-status-2026-11-27.md)

## Safety rules

1. A recorded “done” item is rechecked before the maintenance window.
2. Do not put passwords, SMTP credentials, `ADKey`, exported Cursor state, IIS backups, task XML containing identities, or live `web.config` backups in Git.
3. Do not change the live DSN, `web.config`, app-pool identity, NIC DNS, domain membership, or job enabled state during pre-cutover checks.
4. Do not use `Site_active=2` as the write freeze. It is not verified in source. The hard freeze is: stop the IIS site/app pool, disable the local update task, and keep new SQL jobs disabled.
5. After the domain join, use only production AD DNS on the NIC. Do not leave `10.0.0.131` as secondary DNS.
6. If an expected result below is not obtained, stop. Do not improvise the next step.

## Roles and authority

The human operator does not need to be an AD specialist, but the account has the required authority:

- `CLOUDMICSPROD\jscott`: recorded as a member of Domain Admins on 2026-11-23; reverify below.
- `CLOUDMICSDEV\jscott`: current server-39 profile; verify its current old-domain/local privileges before the window.
- Local recovery account on server 39: not yet proven through the actual recovery channel.

Name these people before scheduling the window:

- Go/no-go owner: **TBD**
- Operator at server 39: **TBD**
- Production AD/DNS owner: **TBD**
- Old-domain recovery owner: **TBD**
- AWS snapshot/restore owner: **TBD**
- SQL owner: **TBD**
- Business acceptance owner: **TBD**

One person may fill several roles, but every role must have a name and a reachable backup contact.

## Evidence already present

Do not repeat destructive setup merely because it appears below.

### Strong evidence — SQL paste-back checks

- `ReMicsDev` clone + overlay: verified on PRODSQL.
- `05_FixOutstandingPrep.sql`: `overall=PASS`.
- Items 1+2: `00c` PASS; disabled `ReMics ProcessTSFile`, 8 steps, correct DB/path, 9/9 TS objects.
- Remicsdev-only modules (`07`): present.
- LAML (`08`): created disabled.
- TSIP compare (`09`): schema/tables/procs and two jobs created disabled.
- Item 5 (`00d`): PASS; 8/8 expected jobs, no foreign paths, no wrong databases, RelInbox paths present.

### Recorded complete — reverify on the DC

- `CLOUDMICSPROD\jscott` in Domain Admins.
- OU `MICS IIS`.
- User `CLOUDMICSPROD\IISReMicsSer`, Domain Users only.
- Computer `IIS-REMICS-PROD` pre-created under `MICS IIS`.
- GPO `MICS IIS Server Rights`, GUID `{4AB59DD9-EF2A-4976-9452-92D831913CF8}`.
- DNS A record `remicsdev.cloudmicsprod.ca` → `10.0.0.39`.

The GPO was populated by direct SYSVOL editing. It must pass the GPO checks below before the join.

## Phase A — checks and preparation to do now

All Phase A work is before downtime unless a step says otherwise.

### A1. Create a restricted evidence folder

Status: **PASS — 2026-12-02 12:11 EST**

The current evidence root is `E:\DomainMoveEvidence\20261202-1211`.
`E:\DomainMoveEvidence\CURRENT.txt` is the stable pointer. Completion and the
printable record are in the
[digital cutover sheet](prod-domain-move-cutover-sheet.md).

On server 39, signed in as an administrator, create a folder that is not inside the repository:

```powershell
$stamp = Get-Date -Format yyyyMMdd-HHmm
$root = "E:\DomainMoveEvidence\$stamp"
New-Item -ItemType Directory -Force -Path $root | Out-Null
icacls $root /inheritance:r
icacls $root /grant:r "SYSTEM:(OI)(CI)F" "Administrators:(OI)(CI)F"
```

Expected:

- The folder exists.
- The evidence base has inheritance disabled.
- Only `SYSTEM`, local `Administrators`, and the named operator have full control.
- The timestamped evidence folder inherits only those restricted permissions.
- Nothing in this folder is committed to Git.

Record `$root` on the digital cutover sheet, which will be printed immediately
before the cutover.

### A2. Reverify the production-domain objects (Windows Server 2012 DC)

Status: **FINAL PASS — post-correction run completed and reviewed
2026-12-03 13:13 EST**

The domain has exactly one DC, `WIN-BICBDCV88UR`. The original script run
reported `repadmin` exit 234, but supplemental inventory proved there are no
replication partners to test. The script now treats a single-DC topology as
not applicable. Reviewed evidence is
`E:\DomainMoveEvidence\20261202-1211\A2-ProdDomainObjects-20261202-125113-reviewed.txt`.

The required post-A3-correction run then passed all 32 checks with no reviews
or failures and confirmed `DSVersion=4` and `SysvolVersion=4`. Final evidence:
`E:\DomainMoveEvidence\20261202-1211\A2-ProdDomainObjects-20261203-131316.txt`
(SHA-256
`352958C7FB34FDE42F032B78EDBED81ABB94CCB5E4E52E1A5149B5F6AE455EA6`).
Do not repeat A2 unless an AD, DNS, GPO, DC-health, account, OU, link, or
computer-object change invalidates this evidence.

RDP to `WIN-BICBDCV88UR` (`10.0.0.85`) as `CLOUDMICSPROD\jscott`.

Use the read-only, Windows PowerShell 4-compatible
[`Test-ProdDomainMoveA2.ps1`](../../scripts/Test-ProdDomainMoveA2.ps1).
It checks identity and authority, service and computer accounts, OU placement,
GPO identity/version/link/filtering, DNS, core DC health, SYSVOL/NETLOGON, and
replication errors. It does not modify AD, DNS, or Group Policy.

On server 39, open the script in the repository and copy its complete contents.
On the DC:

1. Open **Windows PowerShell ISE**, right-click **Run as administrator**.
2. Paste the script into a new script pane.
3. Save it as `C:\Temp\Test-ProdDomainMoveA2.ps1`.
4. In the ISE console pane, run:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
& 'C:\Temp\Test-ProdDomainMoveA2.ps1'
```

The script prints a compact report and saves the same text as
`C:\Temp\A2-ProdDomainObjects-<timestamp>.txt`. Copy the complete text from
`=== ReMics production-domain move A2 verification ===` through
`=== End A2 verification ===` and paste it into the Cursor chat on server 39.
The report contains SIDs and configuration facts but no passwords or keys.

Required result:

- Final line is `OVERALL=PASS`.
- There are no `[FAIL]` or `[REVIEW]` lines.
- `IISReMicsSer` is enabled, available, password-never-expires, SID
  `S-1-5-21-222493761-4099781843-3581977685-1321`, and Domain Users only.
- Exactly one `IIS-REMICS-PROD` computer exists and it is enabled under
  `OU=MICS IIS`.
- GPO computer AD/SYSVOL versions match and its only enabled link is `MICS IIS`.
- The target computer can apply the GPO and no unexpected WMI filter exists.
- DNS returns only `10.0.0.39`.
- SYSVOL, NETLOGON, DCDIAG core tests, and replication-error checks pass.

Do not mark A2 complete merely because the script finishes. Stop and review
every `[FAIL]` or `[REVIEW]` line. Copy the reviewed report into the restricted
evidence folder on server 39, then update the digital cutover sheet.

### A3. Back up and inspect the GPO

Status: **PASS — evidence verified and final A2 rerun passed 2026-12-03**

Exact resume instructions:
[prod-domain-move-next-session-2026-12-02.md](prod-domain-move-next-session-2026-12-02.md).

Verified DC/server inventory:
[prod-domain-move-environment-findings-2026-12-02.md](prod-domain-move-environment-findings-2026-12-02.md).

The corrected INF was imported through Group Policy Management Editor on
2026-12-02. Post-import inspection passed `20/20` with no reviews or failures;
computer AD/SYSVOL versions are both 4 and corrected backup ID is
`04e0190f-306b-4173-b4a7-872b9a2b0c82`. The corrected backup was copied
unzipped to `E:\DomainMoveEvidence\ReMics-A3\20261202-171808`; all eight files
were readable, and the standalone and backup `GptTmpl.inf` copies were
byte-identical. The generated corrected INF was copied to
`E:\DomainMoveEvidence\ReMics-A3-Correction\20261202-143913` and matched its
expected SHA-256. Both folders retain the restricted evidence ACL. Final A2
then passed all 32 checks against GPO version 4. Do not regenerate or re-import
the policy, and do not repeat A2/A3 unless a relevant production-domain object
changes.

The server-39 baseline was exported successfully on 2026-12-02 to:

`E:\DomainMoveEvidence\20261202-1211\server39-before-secpol.inf`

Preliminary comparison shows that the directly written GPO template contains
substantially narrower lists for all five rights. User Rights Assignment policy
replaces each configured list; it does not merge the GPO list with the current
local list.

The original DC backup and reports are preserved in restricted evidence as
`ReMics-A3-20261202-132108.zip` (SHA-256
`04FB8384A8C47589DFA4DDAD6CDCEB2E2CECC7532E26A27A2503F7C32BCD8854`).
Backup ID: `19408a66-cb27-48c6-ad1e-f6587f188d7f`.

Use the Windows PowerShell 4-compatible
[`Backup-Inspect-ProdDomainMoveA3.ps1`](../../scripts/Backup-Inspect-ProdDomainMoveA3.ps1).
It creates a GPO backup, HTML/XML reports, copies and hashes the live
`GptTmpl.inf` and `GPT.ini`, and prints every configured SID. It does not modify
AD, SYSVOL, GPO settings, or links.

On server 39, copy the complete script. Still in elevated PowerShell ISE on the
DC, paste it into a new script pane and save it as
`C:\Temp\Backup-Inspect-ProdDomainMoveA3.ps1`. Run:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
& 'C:\Temp\Backup-Inspect-ProdDomainMoveA3.ps1'
```

The script displays six visible progress stages. Paste its complete compact
report into Cursor. It stores all artifacts below a timestamped folder under
`C:\Temp\ReMics-A3`.

Required checks:

- The GPO backup completes and can be identified by backup ID.
- The report shows computer security settings for User Rights Assignment.
- It shows the intended `IISReMicsSer` SID/account.
- It does not show the GPO linked outside `MICS IIS`.
- `Get-GPO` reported matching DS/SYSVOL computer versions.
- Each complete account/SID list is compared with
  `server39-before-secpol.inf`; built-in service and IIS principals must not be
  silently removed.

Do not rerun `Set-MicsIisServerRightsGpo.ps1`. Do not edit SYSVOL directly
again. If required principals would be removed, redesign and apply the lists
through supported Group Policy tooling, then repeat A2/A3 verification.

#### A3 correction procedure

Windows Server 2012 has no supported GroupPolicy PowerShell cmdlet for User
Rights Assignment. Do not use a script that writes the live `GptTmpl.inf`.
Generate the reviewed security template with
[`New-ProdDomainMoveA3CorrectedPolicy.ps1`](../../scripts/New-ProdDomainMoveA3CorrectedPolicy.ps1),
then import it through Group Policy Management Editor.

On server 39, copy the complete generator script. On the DC, paste it into
elevated PowerShell ISE, save it as
`C:\Temp\New-ProdDomainMoveA3CorrectedPolicy.ps1`, and run:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
& 'C:\Temp\New-ProdDomainMoveA3CorrectedPolicy.ps1'
```

Required generator result: `READY_FOR_GPMC_IMPORT=True`. Save and review the
printed template path and SHA-256 before importing.

In **Server Manager → Tools → Group Policy Management**:

1. Expand **Forest: cloudmicsprod.ca → Domains → cloudmicsprod.ca → Group
   Policy Objects**.
2. Right-click **MICS IIS Server Rights** and select **Edit**.
3. Navigate to **Computer Configuration → Policies → Windows Settings →
   Security Settings**.
4. Right-click **Security Settings** and select **Import Policy**.
5. Select the generated `Mics-IIS-Server-Rights-corrected.inf`.
6. Complete the import and close the editor. Do not edit the file in SYSVOL.
7. Rerun A2 and `Backup-Inspect-ProdDomainMoveA3.ps1`.

The corrected lists must contain:

- Impersonate: LOCAL SERVICE, NETWORK SERVICE, SERVICE, Administrators,
  IIS_IUSRS, and `CLOUDMICSPROD\IISReMicsSer`.
- Replace process token: LOCAL SERVICE, NETWORK SERVICE, SERVICE,
  Administrators, IIS_IUSRS, and `CLOUDMICSPROD\IISReMicsSer`.
- Adjust memory quotas: LOCAL SERVICE, NETWORK SERVICE, Administrators,
  IIS_IUSRS, and `CLOUDMICSPROD\IISReMicsSer`.
- Batch logon: SERVICE, Administrators, IIS_IUSRS, and
  `CLOUDMICSPROD\IISReMicsSer`.
- Service logon: Administrators, IIS_IUSRS, and
  `CLOUDMICSPROD\IISReMicsSer`.

A3 passes only after the corrected GPO backup/report is copied into restricted
evidence, all five preservation comparisons pass, and AD/SYSVOL versions match.

### A4. Verify production DNS and AD network reachability from server 39 without changing its NIC

Status: **PASS — completed 2026-12-03 13:39 EST**

All 13 checks passed. Production DNS and LDAP SRV lookups succeeded;
`remicsdev.cloudmicsprod.ca` resolved only to `10.0.0.39`; TCP ports 53, 88,
135, 389, 445, 464, and 3268 reached `10.0.0.85`. Server 39 remained joined to
`cloudmicsdev.ca`, and its NIC DNS remained unchanged at `10.0.0.131`.
Evidence:
`E:\DomainMoveEvidence\20261202-1211\A4-ProductionReachability-20261203-133902.txt`
(SHA-256
`46C8CA0CC2E7E7AFBB81D0DCBCE11E107FF7CDAFF07B2AF542E91E37F8D4F76E`).
Do not repeat A4 unless the server network, production DNS/DC, or routing
changes.

On server 39, elevated PowerShell:

```powershell
Resolve-DnsName cloudmicsprod.ca -Server 10.0.0.85
Resolve-DnsName _ldap._tcp.dc._msdcs.cloudmicsprod.ca -Type SRV -Server 10.0.0.85
Resolve-DnsName remicsdev.cloudmicsprod.ca -Server 10.0.0.85

53,88,135,389,445,464,3268 | ForEach-Object {
    Test-NetConnection 10.0.0.85 -Port $_ |
        Select-Object ComputerName,RemotePort,TcpTestSucceeded
}
```

Expected:

- The SRV lookup names a production DC.
- `remicsdev` resolves to `10.0.0.39`.
- TCP checks succeed. DNS also uses UDP; the direct `Resolve-DnsName` tests cover the required practical lookup.

Also record:

```powershell
hostname
whoami
Get-CimInstance Win32_ComputerSystem |
    Select-Object Name,Domain,PartOfDomain
Get-DnsClientServerAddress -AddressFamily IPv4
ipconfig /all | Out-File "$root\server39-ipconfig-before.txt"
w32tm /query /status | Out-File "$root\server39-time-before.txt"
```

Do not change NIC DNS yet.

### A5. Prove the recovery account using the real recovery path

`runas` proves a password, not RDP recovery.

Status: **COMPLETE BY OPERATOR ACCEPTANCE, 2026-12-03.** An actual RDP login
as `IIS-REMICS-PROD\Administrator` succeeded. The operator accepted that test
as sufficient for A5. The expired-password condition is deferred to
post-cutover A16; do not record the password.

1. Confirm someone has AWS console, EC2 Serial Console, SSM, or equivalent console access.
2. Sign out of `CLOUDMICSDEV\jscott`; do not merely switch user.
3. RDP or console-login as `IIS-REMICS-PROD\Administrator` (or the chosen local administrator).
4. Confirm the local account can:
   - Open elevated PowerShell.
   - Read `E:\AIProjects\CentralProject`.
   - Read `D:\inetpub\remicsdev`.
   - Open IIS Manager and inspect the `remicsdev` site and `remicsdevapp` pool.
5. Sign out and return to the current account.

Record PASS/FAIL and the recovery method. Do not record the password.

### A6. Preserve Cursor and the current Windows profile

The repository is the authoritative runbook. Local chat restoration is best-effort.

Status: **WAIVED, 2026-12-03.** The repository was pushed through `cc57eef`,
but no `.code-profile` export or closed-Cursor folder backup was achieved after
the available routes failed. The restricted destination exists but is empty.
The operator accepted this risk. Preserve the old `C:\Users\jscott` profile
through post-cutover acceptance.

Before the join:

1. In Cursor, export the active editor profile from **Preferences: Open Profiles (UI)**.
2. Commit/push the repository documentation that is intended to be durable.
3. Fully quit all Cursor processes.
4. From the local-administrator session, copy these folders into a restricted backup below `$root`:
   - `C:\Users\jscott\AppData\Roaming\Cursor`
   - `C:\Users\jscott\.cursor`
   - `C:\Users\jscott\.agents` if present
   - `C:\Users\jscott\AppData\Local\Cursor\AgentStores` if present
5. Preserve the old `C:\Users\jscott` profile until post-cutover acceptance is complete.

Do not redirect the new domain SID to the old profile and do not copy `NTUSER.DAT`. Expect to sign back into Cursor, Git, MCP services, extensions, and credential managers.

The unexecuted junction procedure in [cursor-shared-history-handoff.md](cursor-shared-history-handoff.md) is not part of this cutover unless separately reviewed and tested.

### A7. Export the IIS/server configuration

Status: **PASS, 2026-12-03 14:59 EST.** Evidence is in
`E:\DomainMoveEvidence\20261202-1211\A7-ServerConfig-20261203-145917`.
IIS backup `BeforeProdDomainMove-20261203-145917` exists. All requested
configuration was captured; the task was disabled, the 64-bit `remicsdev`
System DSN was present, and no 32-bit `remicsdev` System DSN was present.
Use `scripts/Export-ProdDomainMoveA7.ps1` only if a relevant configuration
change invalidates this capture.

On server 39, elevated PowerShell:

```powershell
$appcmd = "$env:windir\system32\inetsrv\appcmd.exe"
& $appcmd add backup "BeforeProdDomainMove-$stamp"
& $appcmd list site /config /xml > "$root\iis-sites.xml"
& $appcmd list apppool /config /xml > "$root\iis-apppools.xml"

Get-WebBinding | Format-List * | Out-File "$root\iis-bindings.txt"
Get-ScheduledTask | Where-Object TaskName -eq 'Remicsdev Update Queue Local' |
    Export-ScheduledTask | Out-File "$root\Remicsdev-Update-Queue-Local.xml" -Encoding utf8

Get-SmbShare | Format-List * | Out-File "$root\smb-shares.txt"
Get-SmbShare | ForEach-Object {
    Get-SmbShareAccess -Name $_.Name
} | Format-Table -AutoSize | Out-File "$root\smb-share-access.txt"

reg export "HKLM\SOFTWARE\ODBC\ODBC.INI" "$root\odbc-64.reg" /y
reg export "HKLM\SOFTWARE\WOW6432Node\ODBC\ODBC.INI" "$root\odbc-32.reg" /y

Get-OdbcDsn -Name remicsdev -DsnType System -Platform '32-bit' |
    Format-List * | Out-File "$root\remicsdev-dsn-32.txt"
Get-OdbcDsn -Name remicsdev -DsnType System -Platform '64-bit' |
    Format-List * | Out-File "$root\remicsdev-dsn-64.txt"
```

Copy the live `web.config` into the restricted evidence folder, not the repository:

```powershell
Copy-Item 'D:\inetpub\remicsdev\mics\web.config' "$root\web.config.before"
```

Treat the evidence folder as secret because `web.config`, IIS configuration, Cursor data, and task exports may contain credentials or protected values.

### A8. Export current ACLs

Status: **PASS, 2026-12-03.** Read-only
evidence is in
`E:\DomainMoveEvidence\20261202-1211\A8-Acls-20261203-153030`. All six paths
were present and all recursive `icacls /save` operations passed. No permissions
were changed. The operator approved
[prod-domain-move-a8-acl-matrix.md](prod-domain-move-a8-acl-matrix.md) at
`15:48 EST`; do not apply the matrix before the join.

At minimum:

```powershell
$paths = @(
    'D:\inetpub\remicsdev',
    'D:\develbat',
    'D:\Updates',
    'D:\MicsEmailStaging',
    'D:\MicsWebLogs'
)

foreach ($p in $paths) {
    if (Test-Path $p) {
        $safe = ($p -replace '[:\\]','_').Trim('_')
        icacls $p /save "$root\acl-$safe.txt" /t /c
    }
}
```

Add the actual user-directory root if it differs. Record missing paths instead of silently omitting them.

Build an ACL matrix before cutover for:

- `CLOUDMICSPROD\IISReMicsSer`
- `CLOUDMICSPROD\SQLService`
- `CLOUDMICSPROD\SQLAgentService`
- Local administrators

Specify both share rights and NTFS rights. Do not grant any service account local Administrator.

### A9. Confirm the scheduled task state

The current task is `\Remicsdev\Remicsdev Update Queue Local` and was recorded disabled.

Status: **PASS, 2026-12-03 16:04 EST.** The read-only assertion confirmed
`State=Disabled` and `Enabled=False`; no task setting was changed. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A9-TaskState-20261203-160404`. Reusable
assertion: `scripts/Test-ProdDomainMoveA9.ps1`.

```powershell
$task = Get-ScheduledTask -TaskPath '\Remicsdev\' -TaskName 'Remicsdev Update Queue Local'
$task | Select-Object TaskPath,TaskName,State,
    @{n='UserId';e={$_.Principal.UserId}},
    @{n='LogonType';e={$_.Principal.LogonType}}
```

Expected now: `Disabled`.

The cutover plan does **not** enable this task. If MeUpdate is needed later, recreate it deliberately with `CLOUDMICSPROD\IISReMicsSer` using a reviewed production variant of `scripts/Deploy-UpdateQueueIisTask.ps1`.

### A10. Re-run read-only SQL verification

Status: **PASS, 2026-12-03 17:20 EST.** The server-39 attempt was rejected as
an untrusted-domain login before SQL execution, so the operator ran the
all-in-one script locally on PRODSQL under an authorized production-domain
session. Result: `pass=24 review=8 fail=0`, `OVERALL=PASS`. The reviews were
accepted as five expected `xp_cmdshell` file helpers, harmless
`AssignReleaseType` comment text, deferred `AlertMailProfile`, and the A11 pool
login. Final evidence:
`E:\DomainMoveEvidence\20261202-1211\A10-ManualRun-20261203-172024-PASS.txt`.

On `WIN-P1HBPCLS6V4\PRODSQL`, run the single script:

`docs\remicsdev\sql\remicsdev-build\00e_A10_AllInOneMessages.sql`

Expected:

- Output appears in the SSMS **Messages** tab between `A10_COPY_START` and
  `A10_COPY_END`.
- `OVERALL=PASS`.
- Any `REVIEW` lines are explained and accepted; the expected pre-A11 pool
  login and pre-mail-step `AlertMailProfile` conditions do not force failure.
- New `ReMics*`, LAML, reconcile, mail, and compare jobs remain disabled.
- `ReMicsDev` queue tables contain no unexpected rows.
- `CLOUDMICSPROD\IISReMicsSer` login may still be reported missing until A11.

Copy the complete Messages block into chat for verification, then preserve the
reviewed block in restricted evidence. The script changes no permanent data;
it uses local `#temp` tables only. Do not store secrets.

### A11. Pre-stage and test the production SQL login

This can be completed before the domain join because the SQL server and account already belong to `CLOUDMICSPROD`.

Required result:

- Login `CLOUDMICSPROD\IISReMicsSer` exists on PRODSQL.
- User exists only where intended, especially `ReMicsDev`.
- It has the application’s required database roles and grants.
- It is not accidentally mapped into `micsprod`.
- An `EXECUTE AS LOGIN` test can connect to `ReMicsDev`, execute required functions/procedures, and create/drop a controlled scratch object if DDL is genuinely required.

Do not run `ddl/grant-iisremicsser-universal.sql` unchanged: it names `CLOUDMICSDEV\IISReMicsSer`. Create and review a PRODSQL-specific idempotent script first.

The reviewed A11 candidate is:
`sql/remicsdev-build/10_A11_StagePoolLogin.sql`.

Run it locally on PRODSQL under an authorized production-domain administrator:

1. Leave `@Apply = 0`, execute, and copy `A11_COPY_START` through
   `A11_COPY_END` into chat.
2. After dry-run approval, set `@Apply = 1` and execute again.
3. Preserve the reviewed APPLY Messages block in restricted evidence.

The script validates the A2-recorded SID, refuses any explicit mapping outside
`ReMicsDev`, grants the established UseDbAuth roles and permissions, rejects
fixed-server-role membership, and performs `EXECUTE AS LOGIN` read/function/
procedure/scratch-DDL tests. The procedure and DDL tests are wrapped in an
outer transaction that is rolled back.

Dry run passed at `2026-12-03 17:27 EST`: `pass=7 review=2 fail=0`,
`OVERALL=DRY_RUN_PASS`. The expected reviews were the absent pre-APPLY login
and dry-run no-change marker. APPLY is approved. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A11-DryRun-20261203-172704-PASS.txt`.

The first APPLY attempt hit Msg 15199 in the test because the script changed
from `ReMicsDev` to `master` before `REVERT`. The login/grant section is
idempotent, and the transactional test had rolled back. The script now reverts
in the originating database before switching to `master`; the corrected order
passed a development identity/function/procedure/DDL test. Close the original
PRODSQL query connection before rerunning. Evidence:
`E:\DomainMoveEvidence\20261202-1211\A11-ApplyAttempt-20261203-172900-REVERT-ERROR.txt`.

Final status: **PASS, 2026-12-03 17:47 EST.** The corrected idempotent APPLY
returned `pass=19 review=0 fail=0`, `OVERALL=PASS`. The login has the verified
SID, no fixed-server-role elevation, an explicit user only in `ReMicsDev`, and
the established UseDbAuth roles/grants. Identity read/function/procedure/DDL
tests passed, their transaction rolled back, and no scratch table remains.
Evidence:
`E:\DomainMoveEvidence\20261202-1211\A11-Apply-20261203-174702-PASS.txt`.

### A12. Settle every cutover configuration value

No value may remain “or whatever you settle” on cutover day.

Current working sheet:
[prod-domain-move-a12-configuration-sheet.md](prod-domain-move-a12-configuration-sheet.md).
It records the settled SQL/DSN/pool/LDAP-path/site values without secrets and
holds the remaining operator decisions. Do not edit the live configuration
during A12.

Confirm and record:

- Production LDAP bind user (`ADUser`) and password-store entry (`ADKey`).
- `ADConnectionString`.
- `SQL_INSTANCE`.
- DSN driver, bitness, server, database, and authentication.
- `SiteName`, `SiteNameLocal`, `SiteDomain`.
- Decision for `SiteNameRemote`, `DevUrl`, `TestUrl`, `ProdUrl`, `ProdUrl2`, `ImportUrl`, and `HelpUrl`.
- `Remote_server`.
- `EmailRedirectAllTo=jscott@fcsa.ca` for the parallel window.
- App-pool identity and password-store entry.

Create a sanitized before/after sheet. Do not put secret values in it.

### A13. Define and test the final data-refresh method

This is currently the largest cutover blocker.

The existing target was built by cloning same-instance `micsprod` and applying a remicsdev overlay. The live website continues to write development `remicsdev`. A full rerun of `01_CloneMicsprodToReMicsDev.sql` drops/reloads the target and is not a substitute for an undefined source-to-target refresh.

Before scheduling cutover:

1. Classify table groups and choose the source of truth for each:
   - Shared production reference data from `micsprod`.
   - Website/remicsdev-specific data from development `remicsdev`.
   - Tables that must stay empty (mail/update/inbox/processing queues and logs as decided).
   - Ephemeral TS/ES working tables intentionally excluded.
2. Write an idempotent, SQL-2014-compatible refresh procedure.
3. Run it in a rehearsal against a disposable or resettable target.
4. Record row counts/checksums before and after.
5. Time the rehearsal.
6. Document exactly when the overlay must be reapplied.

No cutover date is approved until this procedure exists and passes rehearsal.

### A14. Define the hard freeze and quiescence checks

The hard freeze is:

1. Announce maintenance.
2. Stop the `remicsdev` IIS site and `remicsdevapp` pool.
3. Confirm no `w3wp.exe` uses that pool.
4. Confirm `Remicsdev Update Queue Local` is disabled.
5. Confirm development `ProcessESFileSQL` and `ProcessTSFileSQL` remain disabled.
6. Confirm all new PRODSQL `ReMics*`/compare/LAML jobs remain disabled.
7. Confirm no active processing rows (`ActiveWorkingFileYN='Y'`).
8. Record queue counts and RelInbox file counts twice, several minutes apart; they must not change.

`Site_active` may be used for a friendly maintenance page only after its behavior is verified. It is not the data-consistency barrier.

### A15. Complete rollback planning

Before the window, write exact rollback actions and owners for:

- IIS/EC2 volume snapshot restore.
- Production computer object disable/reset.
- Old-domain computer object enable/reset/rejoin.
- Production and old DNS records.
- NIC DNS restoration.
- GPO effects.
- `web.config`, DSN, app-pool identity, scheduled task, shares, and ACLs.
- PRODSQL login/user, mail profile, and job enabled states.
- `ReMicsDev` preservation.

Define the rollback boundary:

- Before target accepts writes: configuration rollback is allowed.
- After target accepts writes: stop and reconcile data before rollback; do not silently discard writes.

## Phase B — pre-cutover go/no-go gate

The maintenance window may be scheduled only when all are true:

- [ ] Named owners and contacts recorded.
- [ ] Local recovery login tested through RDP/console.
- [ ] Password store opens outside the old Windows profile.
- [ ] A6 waiver recorded, repository pushed, and old profile retained.
- [ ] AWS snapshot owner and restore method confirmed.
- [ ] DC objects reverified.
- [ ] GPO backup/report reviewed; DS/SYSVOL versions match.
- [ ] Production AD DNS/SRV and required ports reachable from server 39.
- [ ] Only production DNS will be configured after join.
- [ ] IIS, task, DSN, `web.config`, share, and ACL baselines exported.
- [ ] SQL preflight PASS; all new jobs disabled.
- [ ] Production pool login/grants created and tested.
- [ ] Final configuration values settled.
- [ ] Final data-refresh procedure rehearsed, timed, and reconciled.
- [ ] Hard-freeze/quiescence commands tested.
- [ ] Rollback procedure has named AD/AWS/SQL owners.
- [ ] Business acceptance tests and rollback deadline approved.

Any unchecked box is NO-GO.

## Phase C — cutover sequence (outline)

This section is intentionally an outline until Phase A13 and A15 are complete.

1. Start change log; record time and operator.
2. Announce maintenance.
3. Apply hard freeze and prove quiescence.
4. Capture source high-water marks/counts/checksums.
5. Run final refresh; reconcile source/target.
6. Take final EC2/EBS snapshot while the site remains stopped.
7. Change server-39 NIC to production AD DNS only.
8. Verify production SRV lookup, time, DC reachability, and PRODSQL reachability.
9. Join `cloudmicsprod.ca` using `CLOUDMICSPROD\jscott`; reuse the pre-created computer; do not rename it.
10. Restart.
11. Log in first using the proven recovery path if domain login fails; otherwise use `CLOUDMICSPROD\jscott`.
12. Verify secure channel, DC discovery, computer DN/OU, NIC DNS, and time.
13. Run `gpupdate /force`; restart if required.
14. Verify `gpresult` and exported effective user rights before assigning the app-pool identity.
15. Apply the reviewed share/NTFS ACL matrix.
16. While IIS remains stopped, change the correct-bitness System DSN, live `web.config`, app-pool identity, and only the scheduled-task identity/state that was approved.
17. Test SQL access as the pool login, `DB_NAME()=ReMicsDev`, LDAP bind, and filesystem create/read/rename/delete.
18. Start only the IIS app pool/site. Keep SQL jobs/tasks disabled.
19. Run HTTP/login/read/write acceptance from a client.
20. Test reconcile once, mail once, ES once, and TS once while schedules remain disabled.
21. Enable jobs one at a time with an observation interval and explicit sign-off.
22. Enable compare jobs only when both TSIP sides are intentionally running.
23. End maintenance only after technical and business sign-off.
24. Preserve the old profile, backups, logs, and rollback artifacts through the stabilization period.

## A16 — post-cutover project close: rotate the local Administrator password

This is an end-of-project stabilization task, not a pre-cutover go/no-go gate.

1. After technical and business acceptance, set a new password for
   `IIS-REMICS-PROD\Administrator` through an approved secure method.
2. Save it in the approved password store; never record it in this repository
   or the evidence files.
3. Sign out and prove a new RDP login with the rotated credential.
4. Record only PASS/FAIL, date, operator, and recovery method.

## A17 — post-cutover project close: rotate the production service-account password

This is an end-of-project stabilization task, not a pre-cutover go/no-go gate.
It is separate from A16 because it changes the domain account used by the
application rather than the local recovery account.

1. After technical and business acceptance, rotate the password for
   `CLOUDMICSPROD\IISReMicsSer` through an approved production-AD method.
2. Save the new value in the approved password store; never record it in this
   repository, evidence files, command history, or tickets.
3. During one controlled IIS outage, update every active use of the credential:
   - IIS application pool `remicsdevapp`.
   - LDAP provider/app settings (`ADUser` / `ADKey`) in every applicable live
     `web.config`.
   - `\Remicsdev\Remicsdev Update Queue Local` only if that task was
     deliberately recreated with this identity. A disabled legacy task that
     still uses the old-domain identity is not a reason to enable or recreate
     it.
4. Start the pool/site and verify pool startup, LDAP login/search, integrated
   SQL access to `ReMicsDev`, and required filesystem access.
5. If the scheduled task exists under this identity, verify its stored
   credential and disabled/enabled state without enabling it unless separately
   approved.
6. Record only PASS/FAIL, date, operator, affected components, and evidence
   paths.

## Required post-join verification commands

On server 39:

```powershell
whoami
hostname
Get-CimInstance Win32_ComputerSystem |
    Select-Object Name,Domain,PartOfDomain
Get-DnsClientServerAddress -AddressFamily IPv4
Resolve-DnsName _ldap._tcp.dc._msdcs.cloudmicsprod.ca -Type SRV
nltest /dsgetdc:cloudmicsprod.ca /force
Test-ComputerSecureChannel -Verbose
gpupdate /force
gpresult /scope computer /h C:\Temp\server39-gpresult.html
secedit /export /cfg C:\Temp\server39-after-secpol.inf /areas USER_RIGHTS
```

Expected:

- Domain is `cloudmicsprod.ca`.
- Only approved production AD DNS servers are configured.
- DC discovery and secure channel succeed.
- `MICS IIS Server Rights` appears in computer policy.
- Required built-in principals remain present in effective rights.
- `CLOUDMICSPROD\IISReMicsSer` has only the required rights.

Stop before starting IIS if any result fails.
