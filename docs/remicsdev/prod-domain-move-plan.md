---
name: Prod move gap review
overview: "Phase 0 is everything that can be done before server 39 joins cloudmicsprod. The production domain controller is Windows Server 2012, so the account, policy, and DNS clicks are written for that server. The join, web.config cutover, and nightly TSIP compare still come after."
todos:
  - id: diag-script
    content: "Specify the 2014 read-only script: identity, jobs, mail, and a connectivity check to development SQL. Disk space is not a gate."
    status: pending
  - id: cutover-order
    content: Rewrite the cutover so the final data copy, SQL login, NTFS ACLs, DSN, web.config, and app-pool identity change in one stopped window
    status: pending
  - id: webconfig-keys
    content: Write the key-by-key web.config and ODBC DSN before/after, including URLs and EmailRedirectAllTo
    status: pending
  - id: schema-and-procs
    content: Write the SQL 2014 schema rules, table skip list, and the eight-procedure review sheet
    status: pending
  - id: confirm-runtime
    content: Confirm update-queue task vs Agent job, other IIS sites, and whether 1314/1385 still apply under UseDbAuth
    status: pending
  - id: pre-join-prep
    content: "Phase 0, before the join: Windows Server 2012 domain-controller accounts, GPO, and DNS; procedure scripts; secret names only; copy profile-only plans into the repo."
    status: pending
  - id: tsip-compare
    content: "Add micsprod schema tsip_compare for prod and server-39 inputs and outputs, a frequent capture job, and a nightly compare job. Do not alter live tt/te or ParmTablesArchive."
    status: pending
isProject: false
---

# Production domain move — plan and thin spots

Saved into this repo on 2026-11-12. This file is the copy on `E:\` and on GitHub. The Cursor profile copy is not the one to use after a different Windows login. Passwords are not in this file.

Source: [prod-domain-move.md](prod-domain-move.md). Status is still draft (2026-11-06). Nothing has been created on the production domain: no account, database, job, or domain join.

This move does **not** replace `micsprod`. It puts this website server (`IIS-REMICS-PROD`, `10.0.0.39`) into `cloudmicsprod`, and creates a second database, `ReMicsDev`, on the production SQL Server 2014 computer. The live site keeps using development SQL Server 2022 (`EC2AMAZ-9DKDM82\REMICS_DEV` / `remicsdev`) until the cutover sitting.

A SQL Server 2022 backup cannot be restored onto SQL Server 2014 (`12.0.6024.0`). `ReMicsDev` is scripted for 2014 and the rows are copied.

## The steps

```mermaid
flowchart TD
  phase0["Phase 0. Before the join, on the Windows Server 2012 domain controller and on this server"]
  diag2014["1. Read-only check on the 2014 SQL computer"]
  buildDb["2. Create ReMicsDev and copy rows"]
  reviewProc["3. Read the eight procedures"]
  adAccount["4. Confirm the Phase 0 account, policy, and DNS record"]
  joinBox["5. Snapshot, DNS, join, restart, new app-pool account"]
  mailJob["6. Database Mail and one mail job, still disabled"]
  website["7. Point the website at ReMicsDev"]
  compare["8. Compare, then one TS and one ES PDF"]
  tsipStore["9. micsprod TSIP store, capture job, nightly compare"]
  phase0 --> diag2014 --> buildDb --> reviewProc --> adAccount --> joinBox --> mailJob --> website --> compare --> tsipStore
```

**Jobs to create** on the 2014 server, disabled until reviewed. Three run in `ReMicsDev` only: `Email Queue ReMicsDev`, `ProcessESFileSQL ReMicsDev`, `User Tables Reconcile ReMicsDev`. Two more, in step 9, read and write `micsprod` plus `ReMicsDev`: a 15-minute TSIP capture and a 03:30 compare. They do not change live working tables or billing jobs.

**Jobs to leave** on development SQL: the three `acctw_*` billing jobs, anything that writes `micsprod`, backup/DBCC, the duplicate email jobs, and `ReMicsProd` jobs (`ProcessTSFileSQL`, `MtoTLAML`, `TtoMLAML`, `Generate MicsId`).

**Account, policy, and DNS** are created in Phase 0 on the Windows Server 2012 domain controller, before server 39 joins. Step 4 later only confirms they are still in place.

**Website cutover** edits [config/remicsdev/mics/web.config](../../config/remicsdev/mics/web.config): `SQL_INSTANCE` to the 2014 name, `ADDomain` to `CLOUDMICSPROD`, `ADUser` / LDAP to the production domain controller, `SiteName` and `SiteDomain` to the new browser name. `DBName` stays `remicsdev` (SQL treats that as the same database as `ReMicsDev`). `UseDbAuth` stays `true`. System DSN `remicsdev` is repointed at the 2014 instance, database `ReMicsDev`.

## Already called out as not written

The draft’s own “Still to refine” list:

- The read-only script for the 2014 computer (name, domain controller, jobs, Database Mail, Agent account).
- The 2014 schema script and the table-by-table row copy.
- The read-only compare of tables, views, procedures, and row counts.
- A line-by-line read of these eight objects before any new job is enabled: `dbo.user_schema`, `dbo.usp_ESSelect`, `dbo.usp_TSSelect`, `dbo.usp_CalculateBillingEstimateAndActual`, `releases.AssignReleaseType`, `hulme.IOgetFileSizeBytes`, `hulme.IOgetFileSizeBytesAsString`, `hulme.IOlistFilesinDirAsTable`.

## Phase 0 — before server 39 joins the domain

The production domain controller is a **Windows Server 2012** instance. The clicks below use that version: Server Manager opens at sign-in, and the tools are under **Tools** at the top right. Windows Server 2012 R2 has the same Tools menu. The SQL computer is a different machine (Windows Server 2012 R2, SQL Server 2014). Server 39 is Windows Server 2022. If the domain controller has no desktop, stop and do the same settings with PowerShell. Do not guess menu names from a newer Windows.

Server 39 cannot see `cloudmicsprod` (`nltest` status 1355). Nothing in Phase 0 changes its DNS or joins it. Passwords are typed into the password store and into the wizards. They are not written into this plan, the repo, or a text file.

### 0.1 Read-only check on the SQL Server 2014 computer

Do this on the computer where you already open `micsprod`, not on server 39. Sign in the way you already do. Open PowerShell (on Server 2012 R2: Server Manager, Tools, Windows PowerShell). Paste the script. It only reads.

```powershell
Write-Output '--- computer ---'
$cs = Get-WmiObject Win32_ComputerSystem
'{0}  domain={1}' -f $cs.Name, $cs.Domain

Write-Output '--- domain controller for cloudmicsprod ---'
nltest /dsgetdc:cloudmicsprod

Write-Output '--- netbios name ---'
cmd /c 'echo %USERDOMAIN%'

Write-Output '--- dns servers on this computer ---'
Get-WmiObject Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=true' |
  ForEach-Object { '{0}  ip={1}  dns={2}' -f $_.Description, ($_.IPAddress -join ','), ($_.DNSServerSearchOrder -join ',') }
```

Write down, and do not guess any of them:

- The SQL computer's short name and the domain printed next to it.
- From `nltest`: the domain controller name (`DC:`), its IP (`Address:`), and the DNS suffix (`Dom:` or the name after the first dot).
- The NetBIOS name from `%USERDOMAIN%` while you are signed in with a `cloudmicsprod` account. The later account will look like `THATNAME\IISReMicsSer`. Development uses `CLOUDMICSDEV`. Production is expected to be `CLOUDMICSPROD`. If the script prints something else, use the printed name.

Then in SQL Server Management Studio, on that same instance, run:

```sql
SELECT @@SERVERNAME AS server_name, @@SERVICENAME AS instance_name, @@VERSION AS version;
SELECT servicename, service_account, status_desc FROM sys.dm_server_services;
EXEC sp_configure 'xp_cmdshell';
SELECT j.name AS job_name, j.enabled, s.step_id, s.step_name, s.database_name, s.subsystem
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
ORDER BY j.name, s.step_id;
SELECT p.name AS profile_name FROM msdb.dbo.sysmail_profile p;
SELECT a.name AS account_name, a.email_address, s.servername, s.port
FROM msdb.dbo.sysmail_account a
JOIN msdb.dbo.sysmail_server s ON s.account_id = a.account_id;
```

Do not select the mail account's user name or password. Those columns can hold the Amazon key. If a profile is already named `AlertMailProfile`, stop and pick another name before step 6. `xp_cmdshell` is already enabled; the result is only a confirmation. Disk space is not a reason to stop.

Remote Desktop to the domain controller from a computer that can reach the IP `nltest` printed. Server 39 is not that computer. On your workstation or on the SQL computer: Start, type `mstsc`, Computer = that IP. Sign in with your existing `cloudmicsprod` domain admin. If Remote Desktop refuses the connection, on the domain controller someone with a console session turns it on: Server Manager, Local Server, Remote Desktop, Enabled. Do not turn it on from server 39.

### 0.2 Confirm the Windows Server 2012 desktop, then the NetBIOS name

On the domain controller, Server Manager should be open. If you see a command prompt and no Server Manager, this is Server Core. Stop the click steps.

Server Manager, Tools, Active Directory Domains and Trusts. In the left pane, right-click the domain (the name under Active Directory Domains and Trusts), Properties. On the General tab, write down both boxes:

- Domain name (pre-Windows 2000). This is the NetBIOS name you will type before the backslash.
- The DNS name shown above it. This is the suffix you will use in the DNS zone and in the user logon dropdown.

Close the properties. Leave Domains and Trusts open only if you still need the names.

### 0.3 Your own login, before the service account

Server Manager, Tools, Active Directory Users and Computers. The window title on Server 2012 is Active Directory Users and Computers. The left pane starts with Saved queries, then the domain name.

Right-click the domain name, Find. Find is Computers, change the dropdown to Users, Contacts, and Groups. Name: the logon you already use. Find Now.

- If your account is already in this domain and is a member of Domain Admins, do not create a second one. Open that user, Member Of, and confirm Domain Admins is listed. That is the account you will type at the join.
- If it is not in this domain, create it. Right-click the `Users` container (or an existing admins folder if you already keep admins there), New, User. Full name: your name. User logon name: the same logon you use now. In the suffix dropdown, pick the DNS name from step 0.2. The pre-Windows 2000 box fills in by itself and must be 20 characters or fewer. Next. Set the password. Leave "User must change password at next logon" checked for this human account. Do not check "Password never expires" on your own account. Next, Finish. Stay in Users, open the group Domain Admins, Members, Add, type the pre-Windows 2000 name, Check Names, OK.

Write the password only in the password store.

### 0.4 Organizational unit and the service account

Still in Active Directory Users and Computers.

Right-click the domain name, New, Organizational Unit. Name: `MICS IIS`. Leave "Protect container from accidental deletion" checked. OK. On Server 2012 that checkbox is on the new-OU dialog.

Right-click `MICS IIS`, New, User.

- Full name: `IIS ReMics Service`
- User logon name: `IISReMicsSer`
- Suffix dropdown: the DNS name from step 0.2, not a name you type yourself
- User logon name (pre-Windows 2000): `IISReMicsSer`, with the NetBIOS name from step 0.2 already shown in front of the box

Next.

- Type the password twice.
- Uncheck "User must change password at next logon". On Server 2012 that box is checked by default, and it cannot stay checked together with "Password never expires".
- Check "Password never expires".
- Leave "User cannot change password" unchecked.
- Leave "Account is disabled" unchecked.

Next, Finish. The account you will type later is `NETBIOS\IISReMicsSer`, using the NetBIOS name from step 0.2. Leave the account in Domain Users only. Do not add it to Domain Admins, Administrators, or Account Operators.

If the wizard says the password does not meet the complexity requirements, the Default Domain Policy on this 2012 domain is rejecting it. Pick a different password in the password store. Do not weaken the domain policy.

### 0.5 Pre-create the computer account in that folder

The server is still on `cloudmicsdev`, so this domain should not already contain `IIS-REMICS-PROD`. Confirm before you create it: right-click the domain, Find, Computers, name `IIS-REMICS-PROD`, Find Now. The list should be empty.

Right-click `MICS IIS`, New, Computer.

- Computer name: `IIS-REMICS-PROD`
- Computer name (pre-Windows 2000): `IIS-REMICS-PROD`
- User or group: Domain Admins, which is the default. That is who is allowed to complete the later join.
- Leave "Assign this computer account as a pre-Windows 2000 computer" unchecked.

OK. When server 39 joins later, it will use this account and it will already be inside `MICS IIS`, which is what makes the policy apply. Do not also create it under the Computers container.

### 0.6 Group policy on Windows Server 2012

Server Manager, Tools, Group Policy Management. On a domain controller this tool is already installed. If Tools does not list it: Server Manager, Manage, Add Roles and Features, Next through the wizard until Features, check Group Policy Management, Install. Add nothing else.

In the left pane expand Forest, Domains, and the domain. Press F5 if `MICS IIS` is missing. Right-click `MICS IIS`, "Create a GPO in this domain, and Link it here". Name: `MICS IIS Server Rights`. Source Starter GPO: (none). OK.

Click the new GPO. On the Scope tab, "Links" must list only `MICS IIS`. If the domain itself is listed, right-click that link, Delete. Deleting the link does not delete the policy. Leave Security Filtering as Authenticated Users. On a patched Server 2012 domain controller, computer policy is skipped if Authenticated Users is removed from that list. Do not remove it.

Right-click the policy, Edit. In Group Policy Management Editor go to Computer Configuration, Policies, Windows Settings, Security Settings, Local Policies, User Rights Assignment.

For each of these five, double-click the right, check "Define these policy settings", click Add User or Group, type the name, Check Names, OK, then OK again:

- Impersonate a client after authentication — add `NETBIOS\IISReMicsSer` and `Administrators`
- Replace a process level token — the same two
- Adjust memory quotas for a process — the same two
- Log on as a batch job — the same two
- Log on as a service — the same two

When Check Names finds `Administrators`, choose `BUILTIN\Administrators` if it asks. Do not add Domain Users to any of these rights. Defining a right here replaces the list for computers in `MICS IIS`, which is why Administrators has to be in the list beside the service account.

Close the editor.

### 0.7 DNS host record on the Windows Server 2012 DNS server

Server Manager, Tools, DNS. In the left pane expand the server (the domain controller), then Forward Lookup Zones. Click the zone whose name is the DNS suffix from step 0.2. Do not click the `_msdcs` zone. Do not create a new zone. Do not change any existing `micsprod` record.

Right-click that zone, New Host (A or AAAA). On Server 2012 the menu item is "New Host (A or AAAA)...".

- Name: `remicsdev`
- The fully qualified name shown under the box should be `remicsdev.` plus the zone name. If it shows anything else, Cancel.
- IP address: `10.0.0.39`
- Uncheck "Create associated pointer (PTR) record"

Add Host. OK on the success box. Done.

On the domain controller, open a command prompt (Server Manager, Tools, Command Prompt) and run:

```text
nslookup remicsdev 127.0.0.1
```

The answer must be `10.0.0.39`. If `nslookup` uses some other server, run `nslookup remicsdev` and then the domain controller's own IP from step 0.1.

Creating this record does not make server 39 able to see the domain. Server 39's only DNS server is still `10.0.0.131`. Leave Ethernet 3 alone until the join window. Do not add this host record on `10.0.0.131`.

### 0.8 Local administrator password on server 39

This server is Windows Server 2022, not the 2012 domain controller. Do this while you are still signed in as `CLOUDMICSDEV\jscott`.

Win+X, Computer Management, Local Users and Groups, Groups, Administrators. Write down which local accounts are members. You need one that is not a domain account. If the built-in Administrator is disabled, its icon has a down arrow. Do not enable or rename it unless no other local admin exists.

Test the password without signing out: open a command prompt and run `runas /user:.\Administrator cmd`, using the local account name you wrote down. Type the password when asked. A second command prompt from that account means the password works. Close it. If `runas` says the password is wrong, reset it in Computer Management, write the new password only in the password store, and test again. This password is the way back if the new domain login fails after the join.

### 0.9 Secrets the new login must be able to open

Write the list, not the values, into the runbook in the repo:

- `IISReMicsSer` password, in the password store.
- Your domain-admin password for the account from step 0.3, in the password store.
- The local administrator password tested in step 0.8, in the password store.
- `ADKey` for `cloudmicsdev\FCSAAccountOperator`, currently sitting in `D:\inetpub\remicsdev\mics\web.config`. It is re-typed when the config changes. It is not copied into a document.
- The Amazon SMTP key, typed later into the Database Mail wizard on the 2014 server.

Confirm the password store itself opens from a machine other than this Windows profile. After the join, this profile will not be the one you sign in with.

### 0.10 Copy what this login can see and the next one cannot

After the join, `CLOUDMICSDEV\jscott` cannot sign in on server 39, and Windows auth to `EC2AMAZ-9DKDM82` as that user stops. The new domain account and the local Administrator each get an empty profile.

Copy these onto `E:\AIProjects\CentralProject\docs\remicsdev\` before the join, then commit them:

- This plan and the runbook. The Cursor copy is under `C:\Users\jscott\.cursor\plans\` and is part of this profile.
- Any notes that exist only on the Desktop or in Documents.

Also export, into a folder on `E:\` that Administrators can read:

- SSMS registered servers (in SSMS: File, Connect to, or the Registered Servers pane, Export).
- A list of saved Remote Desktop connections. The saved passwords do not export with them. The passwords stay in the password store from step 0.9.

These paths stay on disk for any administrator who can read the drive. Confirm that by running `runas /user:.\Administrator cmd` and from that window opening `E:\AIProjects\CentralProject` and `D:\inetpub\remicsdev`.

- `E:\AIProjects\CentralProject`
- `D:\inetpub`, `D:\develbat`, `D:\MicsBatchProgs`

Push the repo if the remote is the copy you would clone from another machine.

### 0.11 Script the procedures, on this server

In Management Studio on `EC2AMAZ-9DKDM82\REMICS_DEV`, right-click `remicsdev`, Tasks, Generate Scripts. Choose tables, views, stored procedures, and functions. Advanced, Script for Server Version, SQL Server 2014. Script schema only. Save the file under `docs\remicsdev\` in the repo.

Before that file is ever run on the 2014 instance: remove `CREATE USER` and `CREATE LOGIN` for `CLOUDMICSDEV`, replace `CREATE OR ALTER` with drop-then-create, and remove any batch that names `micsprod`, `remicsimport`, `remicsproddev`, or `ReMicsProd`.

Read these eight on `remicsdev` and mark each Fine, Edit, or Uses `xp_cmdshell`: `dbo.user_schema`, `dbo.usp_ESSelect`, `dbo.usp_TSSelect`, `dbo.usp_CalculateBillingEstimateAndActual`, `releases.AssignReleaseType`, `hulme.IOgetFileSizeBytes`, `hulme.IOgetFileSizeBytesAsString`, `hulme.IOlistFilesinDirAsTable`.

Write the `tsip_compare` script for SQL Server 2014 and try the capture once in a scratch database on this instance, against the local `micsprod` copy. Do not run it on the live 2014 `micsprod`.

The website `web.config` edit, the app-pool identity change, and enabling the Agent jobs stay in the join window.

## Settled on 2026-11-12

- `xp_cmdshell` is already enabled on the 2014 instance and is used throughout. The procedure review still checks paths and `micsprod` references. Enabling `xp_cmdshell` is not a separate decision.
- Free disk is not a gate. The databases are similar in size and the 2014 server has terabytes free.
- Acceptance is a parallel run, not one sample file. Every production TSIP and every file import is also run on this server (39) against `ReMicsDev`. Mail from the parallel side is redirected so users do not get a second copy.
- When a TSIP finishes on `micsprod`, the same study is run a few minutes later on server 39 against `ReMicsDev`, and the two outputs are compared.

## What micsprod keeps for a TSIP compare

Queried 2026-11-12 against `micsprod` on `EC2AMAZ-9DKDM82\REMICS_DEV` (compatibility level 120). This is the copy this server can open. The newest queue row is 2026-11-05, so it is behind the live 2014 database. The objects a production run writes are these.

`web.tsip_queue` is the run log. 663 rows from 2026-09-08 through 2026-11-05: 653 finished `TQ_Finish = 0`, 6 finished `2`, 4 finished `-1`. Each row has the MICS user (`TQ_MicsID`), project (`TQ_ArgPC`, for example `bell6_0`), parm file (`TQ_ArgFile`), start, and end. `TQ_ArgDest` is the literal `tsip`. `TQ_EventName` is a Windows event name such as `Global\TSIPJOBmicsprod15668`. There is no run name and no report text. `web.dblogger` stores program, args (256 characters), and return code for the submit. `web.tsip_queue_errors` is the only other TSIP table in `web`.

The calculation rows are the working tables in the user schema: `{tt|te}_{parm}_{run}_{site|ante|chan|parm}`. They are the latest run of that parm and run name only. On 2026-11-05 `bell6` ran `pcn_bmce` four times between 13:54 and 14:02; `bell.tt_pcn_bmce_Inter_*` is stamped 14:02:11, the start of the last of those four. `rctl.tt_vn_c0442c2214_r3_1_*` matches queue job 15664 (`rctl15`, parm `vn_c0442c2214_r3`, start 13:45:39): 7046 site rows, 55 channel rows. A failed run still leaves tables: `tels1` / `leo_tev_on` finished `-1` on 2026-11-03, and `tels.te_leo_tev_on_1_*` remains from 18:43.

`dbo.ParmTablesArchive` is the production history of parm rows. `dbo.usp_BackupParmTablesToArchive` copies every user table whose name ends in `_parm` (the input `tp_*_parm` and the one-row working `tt_*_parm` / `te_*_parm`). A new row is kept when `runname`, `mdate`, or `mtime` changed. 6,919 rows, from 2025-10-31 through the 2026-11-06 03:00 pass. That pass includes the 5 Nov runs, and the row carries `runname` (the queue does not). It does not copy `ft_*` / `fe_*` station tables or `tt_*` / `te_*` site, ante, or chan.

The full run store is on `remicsdev` only, written by the newer program:

- `web.tsip_run` — 71 runs, 2026-06-25 through 2026-10-28, test users (`rctl1`, `bchy1`).
- `web.tsip_run_parm_ts` / `web.tsip_run_parm_es` — the parm row at run time.
- `web.tsip_arc_ts_*` and `web.tsip_arc_te_*` — output site, ante, chan, parm, and statsum, keyed by `run_id` (for example 163,921 archived TS site rows).
- `web.tsip_run_report_line` — 229,683 report lines.

Those `web.tsip_*` tables are not in `micsprod`. The older `remicsdev.tsip_archive` pilot (input `ArchiveFT_*` / `ArchiveFE_*`, output `ArchiveTT_*`, keyed by `RunKey`) has a handful of output runs and stopped 2026-04-01. Its input tables are one or two rows. It is not on `micsprod`, and the current program does not write it.

Report files (`.CASEDET`, `.STUDY`, `.EXEC`, `.ERR`) still go to the user directory on the computer that ran `TpRunTsip`. `micsprod` does not store that path.

`ParmTablesArchive` and the live working tables are not enough for a nightly compare of every run. Step 9 adds a store in `micsprod` that keeps both sides.

## 9. Store both TSIP sides in micsprod and compare each night

New objects only. Do not alter `dbo.ParmTablesArchive`, `web.tsip_queue`, or the live `tt_*` / `te_*` / `ft_*` / `fe_*` tables. Do not change production `TpRunTsip` build `230502-1201`. The script is written for SQL Server 2014 (no `CREATE OR ALTER`).

Create schema `tsip_compare` in `micsprod`. One registry row per run, with `side` of `prod` or `s39`:

- `tsip_compare.run` — `mics_user`, `source_schema`, project, `parm_file`, `run_name`, `protype`, `queue_job_id`, start, finish, and a `pair_id` the nightly job fills when it matches the two sides. Shape follows [web.tsip_run](sql/tsip-archive/001_registry.sql), plus `side`.
- Inputs, copied for that `run_id`: the `tp_*_parm` row, and the station tables that study used (`ft_*` site, ante, chan, titl, shrl, chng, and `fe_*` site, ante, chan, titl, azim, ccal, cloc, shrl). This is the part neither `ParmTablesArchive` nor `web.tsip_run` keeps.
- Outputs, copied for that `run_id`: `tt_*` or `te_*` site, ante, chan, parm, and statsum when that table exists.
- `tsip_compare.diff` — one row per mismatched column after the nightly compare (pair, table, key, column, prod value, server-39 value).

Two SQL Agent jobs on the 2014 instance. Both read and write only inside `micsprod` and `ReMicsDev`. They stay disabled until the script has been read.

**Capture, every 15 minutes during the parallel window.** A single nightly copy would keep only the last run of each parm and run name, because the live working tables are overwritten. `bell6` ran `pcn_bmce` four times in eight minutes on 5 Nov and only the 14:02 tables remain. The capture job:

- Takes each new `web.tsip_queue` row in `micsprod` with status `F` that is not already in `tsip_compare.run`. Copies that run’s inputs and outputs from the live tables while they still match `TQ_TimeStart`. `side` = `prod`. `run_name` comes from the working-table name.
- Takes each new `ReMicsDev.web.tsip_run` row (server 39, the current `develbat` program already writes this) that is not already copied. Copies that run’s archived outputs from `web.tsip_arc_*`, the parm row from `web.tsip_run_parm_*`, and the station input tables from the `ReMicsDev` user schema. `side` = `s39`.
- `ReMicsDev` is on the same 2014 instance after step 2, so this is a cross-database insert. Server 39 does not have to reach back to the development SQL Server for the copy.

**Nightly compare, 03:30.** After the existing parm archive pass at 03:00. For each `prod` run since the previous night that has no `pair_id`, match an `s39` run on schema, parm file, and run name whose start is a few minutes later. Compare inputs first. When the inputs differ, record that and skip treating the output difference as a calculation miss. When the inputs match, compare the output site, antenna, and channel rows and write `tsip_compare.diff`. Leave the snapshots in place. The summary mail goes to `jscott@fcsa.ca` only.

The tables can be created as soon as the 2014 session is open. The jobs stay off until server 39 is replaying production studies into `ReMicsDev`.

## Gaps that change the order of the work

**The site dies at the domain join, and step 7 is too late to save it.** Today the app pool is `CLOUDMICSDEV\IISReMicsSer`. The moment this server leaves `cloudmicsdev`, that account cannot log on. Step 5 then switches the pool to `CLOUDMICSPROD\IISReMicsSer` while `web.config` and the ODBC DSN still point at the development instance. That development instance has no login for the production account. `UseDbAuth` still connects with `Trusted_Connection=yes` as the pool identity ([login-flow.md](login-flow.md)). The new Windows login and the grants (the pattern in [ddl/grant-iisremicsser-universal.sql](ddl/grant-iisremicsser-universal.sql)) have to exist on `ReMicsDev` before the pool identity changes, and `SQL_INSTANCE`, the DSN, and the pool identity have to change in the same stopped window.

**The row copy in step 2 is stale by step 7.** The site keeps writing to development SQL through the procedure review, the AD work, and the join. The plan needs a freeze (`Site_active=2`) and a final copy inside the window. Step 2 should be schema plus a practice copy only.

**Nobody has shown that the 2014 computer can reach development SQL.** This website server cannot see `cloudmicsprod` at all (`nltest` 1355). The copy is described as Import/Export started on the 2014 computer, before the join. The read-only check has to prove a path: the 2014 host can open port 1433 to `EC2AMAZ-9DKDM82\REMICS_DEV`, or this IIS server can open 1433 to the 2014 instance after its DNS server is changed and before it joins. Without one of those, step 2 has no machine that can see both databases.

**Rollback is only an EC2 snapshot of this IIS server.** That does not undo a computer account in `MICS IIS`, the GPO, the `remicsdev` DNS record, Database Mail, or `ReMicsDev`. The plan should say, for each of those, what “undo” is. It should also confirm this IIS VM is actually EC2 (its name is `IIS-REMICS-PROD`, not `EC2AMAZ-*`) and who can take the snapshot.

## Gaps in the cutover checklist

**SQL login for the new pool account is missing.** The schema step says to strip `CLOUDMICSDEV` logins. It never says to create `CLOUDMICSPROD\IISReMicsSer` on the 2014 instance and grant it on `ReMicsDev` only. Database users copied from development will be orphaned; `CREATE USER` for the old domain accounts will not work on this domain.

**NTFS rights for the new account are missing.** After the join, folders granted to `CLOUDMICSDEV\IISReMicsSer` are not granted to the new account. The plan mentions only the email share, and only for the SQL Agent account. The pool account also needs the web tree, `D:\develbat`, user work directories, `D:\MicsEmailStaging`, and `D:\MicsWebLogs`.

**`web.config` is under-specified.** Keys the draft names, with current values:

- `SQL_INSTANCE` = `EC2AMAZ-9DKDM82\REMICS_DEV`
- `DBName` = `remicsdev`
- `ADDomain` = `CLOUDMICSDEV`
- `ADUser` = `cloudmicsdev\FCSAAccountOperator` (password is in `ADKey`; it must be re-typed, not copied into the plan)
- LDAP = `LDAP://WIN-1JI6S8U2NQ9.cloudmicsdev.ca/...`
- `SiteName` / `SiteNameLocal` = `http://remicsdev.cloudmicsdev.ca/mics/`
- `SiteDomain` = `remicsdev.cloudmicsdev.ca`
- `EmailAttachStagingUncRoot` = `\\IIS-REMICS-PROD\MicsEmailStaging`
- `UseDbAuth` = `true`

Not mentioned, and still pointed at `cloudmicsdev.ca`: `SiteNameRemote`, `DevUrl`, `TestUrl`, `ProdUrl`, `ProdUrl2`, `ImportUrl`, `HelpUrl`. `Remote_server` is still `WIN-V9206VTNL3J`, which [environments-and-urls.md](environments-and-urls.md) already lists as unconfirmed. `EmailRedirectAllTo` is empty in the repo copy; the draft says keep it as `jscott@fcsa.ca`. That is a safety change to make during the window, not the current setting. `EmailQueueTable` is `adm.t_EmailQueue_local`.

**“Log on as a service” is not in the GPO.** The four rights match the June 2026 fix for `CreateProcessAsUser` (1314) and `LogonUser` (1385). With `UseDbAuth=true`, batch jobs start as the pool identity and do not impersonate the user, so 1314/1385 are the wrong pass/fail for this cutover. The pool does need “Log on as a service.” A domain GPO that defines that right without `IISReMicsSer` will wipe a local grant on the next `gpupdate`. Add it to `MICS IIS Server Rights`.

**Other sites on this box.** The draft says `remicstest` and any other site still using `CLOUDMICSDEV\IISReMicsSer` gets the new account or is stopped in the same sitting. There is no site list, and `remicstest` has its own database on the development instance. Stopping or repointing it is a separate decision.

**Scheduled task vs Agent job.** The draft says recreate Windows task `Remicsdev Update Queue Local`. The `web.config` comment calls the same work “Update Queue Local agent job,” and `UpdateQueueEnabled` is `true`. Confirm which one actually runs, then write its program, schedule, and account.

## Gaps before any job is enabled

- **Database Mail name collision.** If `AlertMailProfile` already exists on the 2014 instance, stop. The profile name to use instead is not chosen. The Amazon SMTP key is typed into the wizard on that server; it is not stored in this repo.
- **SQL Server 2014 syntax.** The draft covers `CREATE OR ALTER` only. The script pass also has to catch constructs 2014 cannot run (`STRING_AGG`, `CONCAT_WS`, `TRIM`, `OPENJSON`, `DROP ... IF EXISTS`, temporal tables). Instance collation versus `remicsdev` collation is not checked; a mismatch breaks the copy.
- **Which tables are skipped** besides the two email queues. Update-queue and inbox tables (`adm.t_UpdateQueue_local`, `adm.t_InboxProcessing_local`) would replay old work if their rows are copied.
- **Share access for `ProcessESFileSQL ReMicsDev`.** The inbox stays `\\10.0.0.39\d$\updates\primary\UnprocessedESFiles`. The 2014 Agent account needs that share, and the eight job steps are not pasted anywhere in the plan. `xp_cmdshell` is already on; the procedure review is about paths and `micsprod` references.
- **File-import parallels still need a compare rule.** Production `TpRunTsip` is build `230502-1201`; this server’s copy is newer, so report text can differ when the calculation matches. The TSIP side of that compare is step 9. `import`, `venn2`, and `hulme2` still fail because `remicsimport` and `remicsproddev` are not copied. ISED stays out. `EmailRedirectAllTo` on the parallel side is what keeps the second run from mailing the user; it is empty in the repo `web.config` today.

## Suggested order to fill this in

Write the missing detail into [prod-domain-move.md](prod-domain-move.md) before any join. Do the pieces the draft already named, with the order fix included:

1. Read-only 2014 script, plus a connectivity check to development SQL. Disk space is not a stop condition.
2. Cutover sequence: practice copy, then in one stopped window the final copy, the `CLOUDMICSPROD\IISReMicsSer` login and grants, NTFS ACLs, DSN, `web.config`, and the pool identity together. Rollback line for AD, DNS, mail, and `ReMicsDev` beside the IIS snapshot.
3. Key-by-key `web.config` / DSN before-and-after, including the URLs the draft skips and `EmailRedirectAllTo`.
4. Schema-script rules for SQL Server 2014, the table skip list, and the eight-procedure review sheet.
5. Confirm the update-queue task, the other IIS sites, and whether 1314/1385 are still the acceptance test under `UseDbAuth`.
6. Step 9: `tsip_compare` in `micsprod`, the capture job, and the nightly compare job. Write the SQL Server 2014 script before any job is enabled.
