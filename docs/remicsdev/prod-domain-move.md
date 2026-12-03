# Move the website server into cloudmicsprod

Explicit operator runbook: [prod-domain-move-cutover-runbook.md](prod-domain-move-cutover-runbook.md).

Working/history plan, including Phase 0: [prod-domain-move-plan.md](prod-domain-move-plan.md).

**Status:** Historical design/reference. No domain join yet. Use the explicit runbook above for all new pre-cutover checks and the maintenance window. Progress and evidence: [prod-domain-move-status-2026-11-27.md](prod-domain-move-status-2026-11-27.md).

### Target shape on `cloudmicsprod` (clarified 2026-11-27)

- **Two databases on PRODSQL:** `micsprod` and `ReMicsDev`. **Both have websites** (live MICS on `.104` → `micsprod`; remicsdev on `IIS-REMICS-PROD` → `ReMicsDev` after cutover).
- **`ReMicsDev` loads only from its own site:** TS and ES files submitted on the remicsdev website drop into `\\IIS-REMICS-PROD\Updates\...\RelInbox` and are loaded by **`ReMics ProcessTSFile`** and **`ReMics ProcessESFileSQL`** on PRODSQL (enabled after cutover, step 10). No post-cutover dependency on `cloudmicsdev`, `REMICS_DEV`, or `.67` inboxes for that site.
- **`micsprod`** keeps its own website and its own loaders (`ProcessTSFile`, `ESLoad - Production - AllInOne` when enabled).
- **TSIP dual-run + compare:** Every TSIP is run against **both** `micsprod` and `ReMicsDev`. Agent jobs capture both sides and compare them (working-plan §9 / `tsip_compare` capture + nightly compare). That is separate from RelInbox file loaders.
- Dev-only path **`ProcessTSFileSQL` → `ReMicsProd` on `REMICS_DEV`** stays on development SQL for LAML until you retire it; it is **not** how the moved remicsdev site loads TS after cutover.

You are the domain admin for this work. The steps below are the ones you click yourself.

Four EC2 instances matter on the production side (SQL, DC, live MICS web, and this development IIS box):

- This website server (development RemIcs). Confirmed: short name `IIS-REMICS-PROD`, full name `IIS-REMICS-PROD.cloudmicsdev.ca`, IP `10.0.0.39`, domain `cloudmicsdev.ca`. Its only DNS server is `10.0.0.131`. From here, Windows cannot see `cloudmicsprod` (`nltest` returns "no such domain"). That is expected until the DNS change in the join steps. **This is not the live production MICS web host.**
- The **live production MICS web** host. Confirmed 2026-11-25: IP `10.0.0.104`, NetBIOS `WIN-V9206VTNL3J` on `CLOUDMICSPROD`, userdirs at `D:\Inetpub\micsprod\mics\userdirs`. See [production-hosts-and-accounts.md](production-hosts-and-accounts.md).
- The production SQL computer. Separate EC2 instance from the domain controller. Short name `WIN-P1HBPCLS6V4`. Instance you type in SQL Server Management Studio: `WIN-P1HBPCLS6V4\PRODSQL`. SQL Server 2014 SP3, version `12.0.6024.0`, on Windows Server 2012 R2. Database `micsprod` is already there. SQL Server runs as `CLOUDMICSPROD\SQLService`; Agent as `CLOUDMICSPROD\SQLAgentService`. `xp_cmdshell` runs as `SQLService`.
- The production domain controller. Separate EC2 instance. Short name `WIN-BICBDCV88UR`, IP `10.0.0.85`. DNS / forest name `cloudmicsprod.ca`. NetBIOS `CLOUDMICSPROD`.

The development database is on a different, newer SQL Server. Confirmed today: `EC2AMAZ-9DKDM82\REMICS_DEV` is SQL Server 2022 (`16.0.4175.1`) on Windows Server 2022. A backup from SQL Server 2022 cannot be restored onto SQL Server 2014. `ReMicsDev` is created empty, the tables and procedures are scripted for SQL Server 2014, and the rows are copied.

`remicsdev` and `ReMicsDev` are the same name to SQL Server. `micsprod` is a different database. Nothing in this plan replaces it.

## Environment facts (2026-11-06, domain/SQL names confirmed 2026-11-16)

Checked from this website server, plus what you confirmed about production. This website server cannot see the production domain until its DNS changes. Domain and SQL instance names below were printed on production hosts.

### Production, confirmed by you

- Domain NetBIOS: `CLOUDMICSPROD`. DNS / forest name: `cloudmicsprod.ca`. You are the domain admin for this move.
- Domain controller: `WIN-BICBDCV88UR` at `10.0.0.85` (separate EC2 instance from SQL).
- SQL instance: `WIN-P1HBPCLS6V4\PRODSQL` on host `WIN-P1HBPCLS6V4` (separate EC2 instance from the DC).
- SQL Server (`PRODSQL`) runs as `CLOUDMICSPROD\SQLService` (Running). SQL Server Agent (`PRODSQL`) runs as `CLOUDMICSPROD\SQLAgentService` (Running). Confirmed 2026-11-16 from `sys.dm_server_services`; `xp_cmdshell whoami` = `cloudmicsprod\sqlservice` confirmed 2026-11-25.
- Live production web for MICS userdirs: `10.0.0.104` / `WIN-V9206VTNL3J`. Path `D:\Inetpub\micsprod\mics\userdirs` (no `Inetpub\mics`). Full note: [production-hosts-and-accounts.md](production-hosts-and-accounts.md).
- Database `micsprod` is on that domain, on that SQL Server 2014 instance.
- Database `ReMicsDev` on `WIN-P1HBPCLS6V4\PRODSQL`: created empty 2026-11-16; clone+overlay verified 2026-11-27 (`LIKELY_CLONE_PLUS_OVERLAY`, ~46 GB, queues empty).
- Production collation seen on the size query: `Latin1_General_CI_AI`. One reported size was about `84545` MB (almost certainly `micsprod`; confirm `ReMicsDev` size separately if needed).
- SQL Server version, as reported by that instance:

```text
Microsoft SQL Server 2014 (SP3) (KB4022619) - 12.0.6024.0 (X64)
Sep  7 2018 01:37:51
Copyright (c) Microsoft Corporation
Standard Edition (64-bit) on Windows NT 6.3 <X64> (Build 9600: ) (Hypervisor)
```

- `12.0.6024.0` is SQL Server 2014 Service Pack 3. Standard Edition. 64-bit.
- `Windows NT 6.3` build `9600` is Windows Server 2012 R2, 64-bit. `Hypervisor` means the computer is a virtual machine.
- Database Mail is already on. Profile: `FCSA Mail Profile`. Accounts: `SES` and `SESProd`, both from `mics@fcsa.ca` to `email-smtp.ca-central-1.amazonaws.com` port `587`. There is **no** profile named `AlertMailProfile`, so the parallel `ReMicsDev` mail path can create that name without colliding. Do not edit `FCSA Mail Profile`, `SES`, or `SESProd`.

Older notes in this repo say "the 2012 server" for the `TpRunTsip` build `230502-1201`, and "the 2014 server" for the two `CASEDET` files. The version string above is the database computer: Windows Server 2012 R2 running SQL Server 2014 on `WIN-P1HBPCLS6V4`. We have not yet proved that this is the same computer as the one that runs that `TpRunTsip` build.

### Development SQL, queried today

Instance `EC2AMAZ-9DKDM82\REMICS_DEV`:

```text
Microsoft SQL Server 2022 (RTM-CU17) (KB5048038) - 16.0.4175.1 (X64)
Dec 13 2024 09:01:53
Copyright (C) 2022 Microsoft Corporation
Developer Edition (64-bit) on Windows Server 2022 Datacenter 10.0 <X64> (Build 20348: ) (Hypervisor)
```

- `16.0.4175.1` is SQL Server 2022, cumulative update 17. Developer Edition.
- The operating system is Windows Server 2022 Datacenter, build `20348`, also a virtual machine.
- SQL Server runs as `CLOUDMICSDEV\SQLService`. SQL Agent runs as `CLOUDMICSDEV\SQLAgentService`.
- Development database `remicsdev` collation: `Latin1_General_CI_AI`. Size about `46000` MB (printed 2026-11-16). Matches production `Latin1_General_CI_AI`. No collation change for `ReMicsDev`.

A backup made by SQL Server 2022 cannot be restored onto SQL Server 2014. That is why `ReMicsDev` is created with scripts set to SQL Server 2014, and the rows are copied. SQL Server 2014 also cannot run `CREATE OR ALTER`.

### This website server, queried today

- Short name `IIS-REMICS-PROD`. Full name `IIS-REMICS-PROD.cloudmicsdev.ca`. IP `10.0.0.39`.
- Domain `cloudmicsdev.ca`.
- The only DNS server on the network card `Ethernet 3` is `10.0.0.131`.
- Asking Windows for a `cloudmicsprod` domain controller fails: `nltest` status `1355` (`ERROR_NO_SUCH_DOMAIN`). This computer cannot see the production domain until the DNS change in the join steps.

### Agent jobs on `WIN-P1HBPCLS6V4\PRODSQL` (printed 2026-11-16)

Leave every existing job alone. A new job that writes `ReMicsDev` is named with the prefix `ReMics `. Highlights:

- Billing already present and enabled on `micsprod`: `acctw_HarvestDailyUsage`, `acctw_MonthClose`, `acctw_NightlyFeesDb`, `acctw_NightlySnapshots`. Do not create a second copy.
- Production TS load `ProcessTSFile` is **enabled** on `micsprod` (12 steps). Do not touch it for this move.
- `Generate MicsId` exists, disabled, database `micsprod`.
- ES/TS/Antenna load jobs exist for `micsprod` and `micsrel` (mostly disabled). Leave them.
- Backup/DBCC jobs for `master` / `micsprod` / `micsrel` / `model` / `msdb` stay as they are. Do not add RemicsDev backups in this move unless you decide later.
- No job named `Email Queue`, `Email Queue Local`, or `Email Queue ReMicsDev` on that print. No job targeting `ReMicsDev` yet on that print.

Added after that print: on 2026-11-19 the disabled job `ReMics User Tables Reconcile` was created. It does not run on its own until the test in step 8.
- Enabled jobs `Send Backup To SQL 2022` and `Send TS Files to DEV` exist, but they are **not** proof of SQL port reachability.

### Copy path (confirmed 2026-11-16)

`Test-NetConnection EC2AMAZ-9DKDM82 -Port 1433` from `WIN-P1HBPCLS6V4` **failed**. Do **not** start Import/Export on the 2014 host expecting to pull from development SQL.

Use this website server (`IIS-REMICS-PROD` / `10.0.0.39`) as the bridge instead:

1. It already reaches development SQL (`EC2AMAZ-9DKDM82\REMICS_DEV` / `remicsdev`).
2. After Ethernet 3’s first DNS is set to `10.0.0.85` (and before or during the join window), prove it can open port 1433 to `WIN-P1HBPCLS6V4` / `WIN-P1HBPCLS6V4\PRODSQL`.
3. Run the practice and final row copies from server 39 (or any workstation that can see **both** instances), source `remicsdev`, destination `ReMicsDev`. Do not require the 2014 box to see development SQL.

### Not known yet

- Free disk space on the drive that holds `micsprod` / `ReMicsDev` (development `remicsdev` is about `46000` MB).
- Whether server 39 can open port 1433 to `WIN-P1HBPCLS6V4` once its DNS points at `10.0.0.85` (test before relying on the copy).

## What "full computer name" means

The short name is `IIS-REMICS-PROD`. The full name today adds the development domain after a dot: `IIS-REMICS-PROD.cloudmicsdev.ca`. After the move the short name stays. The part after the dot becomes `cloudmicsprod.ca`, so the full name is `IIS-REMICS-PROD.cloudmicsprod.ca`.

## What we already learned on this server

Development SQL Agent runs as `CLOUDMICSDEV\SQLAgentService`. SQL Server itself runs as `CLOUDMICSDEV\SQLService`.

Database Mail on the development SQL Server, which is the setup we copy:

- Profile name: `AlertMailProfile`
- Mail account name: `SES_AGENT_ACCOUNT`
- From address: `mics@fcsa.ca`
- SMTP server: `email-smtp.ca-central-1.amazonaws.com`, port `587`, encrypted
- The sign-in for that SMTP server is an Amazon key stored inside SQL Server. Leave it there. Do not copy it into a document, a ticket, or this plan. When the 2014 server needs it, you type it into the Database Mail wizard on that server.

Three mail jobs are turned on today, all reading the same development database: `Email Queue`, `Email Queue Local`, and `Email Queue39`. Those three are one queue. The production SQL Server gets two mail jobs, not three: one reads the `micsprod` mail queue, and one reads `ReMicsDev.adm.t_EmailQueue_local`. Mail goes out only from the web server the job was submitted on. The copy of that file on the other web server updates the other database and does not send a second message.

Procedures and functions in `remicsdev` whose text mentions the old domain, `xp_cmdshell`, or `micsprod`. These eight get a line-by-line look before any job is allowed to call them:

- `dbo.user_schema`
- `dbo.usp_ESSelect`
- `dbo.usp_TSSelect`
- `dbo.usp_CalculateBillingEstimateAndActual`
- `releases.AssignReleaseType`
- `hulme.IOgetFileSizeBytes`
- `hulme.IOgetFileSizeBytesAsString`
- `hulme.IOlistFilesinDirAsTable`

No procedure text mentioned `EC2AMAZ` or `IIS-REMICS`. Those names live in the Agent jobs and in `web.config`, not in the procedures. The eight above are still reviewed because `xp_cmdshell` runs a command on the SQL computer, and a procedure that names `micsprod` would touch the live billing database.

## Jobs to port, and jobs to leave

Create these on the 2014 server only after its own job list is printed, and only under new names so they cannot replace a job that is already there. A job that writes `ReMicsDev` is named with the prefix `ReMics `, so it is obvious in the Agent list. A job that writes `micsprod` does not get that prefix.

Each website loads **its own** RelInbox into **its own** database. Do not point a `ReMics*` job at the `.104` inbox or a `micsprod` job at the `IIS-REMICS-PROD` inbox.

- `Email Queue micsprod`. Reads the production mail queue (`adm.t_EmailQueue` on `micsprod`). Sends only mail for work submitted on the production website.
- `ReMics Email Queue`. Reads `ReMicsDev.adm.t_EmailQueue_local`. Uses Database Mail profile `AlertMailProfile`. Schedule every 2 minutes. Sends only mail for work submitted on this website (`IIS-REMICS-PROD`). The script is [sql/remicsdev-build/04_ReMicsEmailQueue.sql](sql/remicsdev-build/04_ReMicsEmailQueue.sql). Create it disabled. The profile and the one-message test are step 9, after the website is on `ReMicsDev`. The script will not start the job while any unsent row is not the test message to `jscott@fcsa.ca`.
- `ProcessTSFile` stays the production TS loader and keeps writing `micsprod` (production website). **Required:** `ReMics ProcessTSFile` on PRODSQL, disabled until step 10 — reads `\\IIS-REMICS-PROD\Updates\TSFiles\RelInbox`, writes **`ReMicsDev`**. This replaces the post-cutover role of `ProcessTSFileSQL` → `ReMicsProd` on `REMICS_DEV` for the remicsdev site.
- `ESLoad - Production - AllInOne` / production ES loader reads `.104` RelInbox → `micsprod`. **`ReMics ProcessESFileSQL`** (already created disabled by `05`) reads `\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox` → `ReMicsDev`. Rewrite MeUpdate stays on `D:\updates\primary\UnprocessedESFiles` and is not this job.
- `ReMics User Tables Reconcile`. Nightly housekeeping for the website database. Daily at 02:30. Created disabled on `PRODSQL` on 2026-11-19. Script: [sql/remicsdev-build/03_UserTablesReconcileReMicsDev.sql](sql/remicsdev-build/03_UserTablesReconcileReMicsDev.sql). Test after cutover: step 8.
- **Compare jobs** (`tsip_compare` capture + nightly compare — section 9 of the working plan): read/write compare store using `micsprod` and `ReMicsDev` for testing. They do not load RelInbox files and do not replace the classic import jobs.

### Inbox copy between websites (optional for parallel replay)

**Primary rule:** each database is loaded only by files submitted on **its** website. Cross-copy is **not** required for `ReMicsDev` to function after cutover.

Optional later: copy a file into the other site’s RelInbox to force the same payload through both loaders for a hands-on parallel check. The copy must not insert a mail-queue row. Prefer the **compare jobs** for ongoing testing. After cutover, do not read inboxes or SQL on `cloudmicsdev` / `REMICS_DEV` for the remicsdev site.

Leave these on the development SQL Server. Do not create them on the 2014 server:

- `acctw_HarvestDailyUsage`, `acctw_NightlySnapshots`, `acctw_MonthClose`. Production already runs its own copies against `micsprod`. A second copy would write the billing tables twice.
- `Index Rebuild Micsprod`, `Updating Usage And Spectrum Data`, `Restore Micsprod From Prod Fridays`, `Refresh ReMicsDev From micsprod Manual`. They target `micsprod` or they refresh one database from the other.
- Every `BACKUP` and `DBCC` job. Those belong to the development instance.
- `Email Queue` and `Email Queue39`. They read the same development queue as `Email Queue Local`. The two production mail jobs above replace all three.
- `ProcessTSFile` on the development SQL Server. It is already off.
- `ProcessTSFileSQL`, `MtoTLAML`, `TtoMLAML`, `Generate MicsId` on `REMICS_DEV` / `ReMicsProd`. Leave them on development for LAML. After cutover the remicsdev **website** does not use them; TS for that site is `ReMics ProcessTSFile` → `ReMicsDev` on PRODSQL.
- `RemIcs Gate F Regression`. It is a test job and it also sends mail. Leave it off the 2014 server for this move.

The website's update-queue task is a Windows scheduled task on this server (`Remicsdev Update Queue Local`), not a SQL Agent job. Recreate that task after the join, with the new account. Do not create a SQL Agent job that remote-controls this server.

## Mail, in parallel

Database Mail is a feature of the SQL Server program. It is not stored inside `ReMicsDev` or `micsprod`. Copying tables does not copy it. The 2014 server does not send mail the way this development server does, so we add the development setup beside whatever the 2014 server already uses.

Rules:

- Production already uses profile `FCSA Mail Profile` with accounts `SES` / `SESProd`. Leave those alone.
- `AlertMailProfile` does **not** exist yet. Create it in step 9, after the website is on `ReMicsDev`. Same pattern as development. Do not rename or reuse `FCSA Mail Profile`.
- Add a new mail account (or a dedicated account under the new profile) with SMTP `email-smtp.ca-central-1.amazonaws.com`, port `587`, encrypted, from `mics@fcsa.ca`. Type the Amazon key and password in the wizard. Do not save them in a file in this project.
- Put that account in profile `AlertMailProfile`. In profile security, allow `CLOUDMICSPROD\SQLAgentService`. Do not make it available to every database user.
- Create table `adm.t_EmailQueue_local` inside `ReMicsDev` if the schema script did not already create it. Copy the table shape. Do not copy the rows. Old unsent rows would go out again when the new job starts.
- Keep `EmailRedirectAllTo` as `jscott@fcsa.ca` until you say otherwise, so a test cannot email a customer.
- The new job stays disabled until the step 9 test row to `jscott@fcsa.ca` succeeds. Do not turn on the 2-minute schedule in that same sitting.
- `CLOUDMICSPROD\SQLAgentService` on the 2014 server must be allowed to read `\\IIS-REMICS-PROD\MicsEmailStaging`. Today the development Agent account is `CLOUDMICSDEV\SQLAgentService`. You grant the share after this website server has joined the domain.

## Procedure review

After the schema script is on `ReMicsDev`, and before any new job is enabled, print the text of the eight objects listed above. For each one, mark it:

- Fine. No server name, no old account, no `micsprod`.
- Edit. It names the old domain, a file folder on the old SQL computer, or `micsprod`. Change that line so it stays inside `ReMicsDev`, or do not create the object.
- Uses `xp_cmdshell`. `usp_ESSelect`, `usp_TSSelect`, and the `hulme.IO*` functions do this. `xp_cmdshell` runs a Windows command as the SQL Server service account. On the 2014 server that command runs only if you turn `xp_cmdshell` on, which is off by default and stays off unless one of these objects is actually called by the ES or TS test. Turning it on is a separate decision, written down at the time, and it is not turned on for the whole server "just in case."

`usp_CalculateBillingEstimateAndActual` is on the list because the job of the same idea writes billing tables. It is not created on the 2014 server if its text mentions `micsprod`.

## Order of work

```mermaid
flowchart TD
  diag2014["1. Read-only check on the 2014 SQL computer"]
  buildDb["2. Create ReMicsDev and copy rows"]
  reviewProc["3. Read the eight procedures"]
  adAccount["4. Create the account, OU, policy, and browser name"]
  joinBox["5. Snapshot, change DNS, join this server, restart"]
  mailJob["6. Two mail jobs, file-import pairs, and the inbox copy"]
  website["7. Point the website at ReMicsDev"]
  reconcile["8. Test ReMics User Tables Reconcile"]
  mailProfile["9. AlertMailProfile, then test ReMics Email Queue"]
  compare["10. Compare, then ES and TS PDFs"]
  diag2014 --> buildDb --> reviewProc --> adAccount --> joinBox --> mailJob --> website --> reconcile --> mailProfile --> compare
```

## 1. Read-only check on the SQL Server 2014 computer

Domain controller, DNS, Agent account, mail profiles, job list, and collation are already confirmed. Prod→dev SQL 1433 failed; see **Copy path** above. Still useful on `WIN-P1HBPCLS6V4`:

- Free disk on the drive that holds `micsprod` / `ReMicsDev` (need headroom for ~46000 MB from development `remicsdev`).

## 2. Build ReMicsDev (micsprod clone + remicsdev-only overlay)

Still before the join. The website keeps running against the development database while you do this. Prod→dev 1433 failed, so shared content comes from **same-instance `micsprod`**, not from development row-copy.

Details: [sql/remicsdev-build/README.md](sql/remicsdev-build/README.md).

1. ~~Create `ReMicsDev`.~~ Done 2026-11-16: empty database already exists on `WIN-P1HBPCLS6V4\PRODSQL`. Do not recreate it. Do not click `micsprod` as a drop/replace target.
2. On PRODSQL, in SSMS, open [`sql/remicsdev-build/01_CloneMicsprodToReMicsDev.sql`](sql/remicsdev-build/01_CloneMicsprodToReMicsDev.sql). Run it with `@Execute = 0` and read the counts. Then set `@Execute = 1`. It reads `micsprod` and writes `ReMicsDev`. Queue and logger tables are created empty. It will not run on the development instance.
3. On `EC2AMAZ-9DKDM82\REMICS_DEV`, in SSMS, open [`sql/remicsdev-build/02_DiffMicsprodToRemicsDev.sql`](sql/remicsdev-build/02_DiffMicsprodToRemicsDev.sql). It compares development `micsprod` with development `RemicsDev` (the website database). `ReMicsProd` is LAML and is not the source. It writes chunked `.sql` files under `C:\Temp\ReMicsDevOverlay` on that server. Copy those files, in name order, into a window on PRODSQL, database `ReMicsDev`. Read the review rows before you let those batches run. Do not save the generated files in the repo.
4. A later refresh of shared rows is another run of the clone script with `@AllowNonEmpty = 1`. That drops and reloads `ReMicsDev`, so the overlay has to be applied again afterwards. Do not copy queue rows.

## 3. Read the eight procedures

Run the review query from the runbook against `ReMicsDev`. Mark each object Fine, Edit, or Uses `xp_cmdshell`, using the rules above. Do not enable a job that calls an object you have not marked.

## 4. Create the account, the policy, and the browser name

**Done on the DC 2026-11-23** (Phase 0). Full click path, Impersonate GUI gotcha, SYSVOL template method, and Server 2012 PowerShell paste notes: [prod-domain-move-plan.md](prod-domain-move-plan.md) sections 0.3–0.7.

Summary of what exists now on `WIN-BICBDCV88UR` (`10.0.0.85`):

- OU `MICS IIS`
- User `CLOUDMICSPROD\IISReMicsSer` (Domain Users only; SID `S-1-5-21-222493761-4099781843-3581977685-1321`)
- Computer `IIS-REMICS-PROD` pre-created in that OU
- GPO `MICS IIS Server Rights` (`{4AB59DD9-EF2A-4976-9452-92D831913CF8}`), linked only to `MICS IIS`, five user rights in `GptTmpl.inf` via [`scripts/Set-MicsIisServerRightsGpo.ps1`](../../scripts/Set-MicsIisServerRightsGpo.ps1) (GPMC Impersonate dialog blocked OK without Administrators+SERVICE; template used instead)
- DNS A record `remicsdev.cloudmicsprod.ca` → `10.0.0.39` (verified with `nslookup remicsdev 127.0.0.1`)

On Server 2012 RDP sessions, use **Windows PowerShell ISE** or Notepad→`.ps1` rather than the blue console for paste. Do not install PowerShell 7 on the DC for this. Passwords stay in the password store only.

Step 5 below still confirms these objects are present before the join; do not recreate them.

## 5. Join this website server

On this server, before you change anything: take an EC2 snapshot. Test a local administrator password that is not a domain account. Write down the current DNS server, which is `10.0.0.131`. Restoring the snapshot is the way back.

1. Control Panel, Network and Sharing Center, Change adapter settings.
2. Right-click Ethernet 3, Properties, Internet Protocol Version 4, Properties.
3. Set the first DNS server to `10.0.0.85` (domain controller `WIN-BICBDCV88UR`). Leave `10.0.0.131` as the second DNS server for now, so this box can still find the development SQL Server during the copy.
4. System, Computer name, Change. Select Domain. Type `cloudmicsprod`. If Windows says it cannot find the domain, type `cloudmicsprod.ca` instead.
5. Sign in with your `CLOUDMICSPROD` administrator account. Restart when asked. Do not rename the computer.
6. After the restart, on the domain controller `WIN-BICBDCV88UR`, Active Directory Users and Computers, open the Computers folder, and drag `IIS-REMICS-PROD` into `MICS IIS`.
7. On this server, open PowerShell and run `gpupdate /force`, then restart once more.
8. In IIS Manager, Application Pools, `remicsdevapp`, Advanced Settings, Identity, Custom account, `CLOUDMICSPROD\IISReMicsSer` and the password. If Windows asks to grant "Log on as a service," click Yes.
9. Recreate the scheduled task `Remicsdev Update Queue Local` so it runs as that same account.

Only remicsdev matters on this box for the move. Other IIS sites here are vestigial (primary code on Bill’s IIS server); do not block the cutover on them.

## 6. Mail jobs, file-import pairs, and the inbox copy

After the join, grant `\\IIS-REMICS-PROD\MicsEmailStaging` read permission to `CLOUDMICSPROD\SQLAgentService`, and grant that account (and the SQL Server service account that runs `xp_cmdshell`, today `SQLService` on remicsdev) Change/Modify on `\\IIS-REMICS-PROD\Updates` so classic RelInbox select/archive/delete works. Keep MeUpdate's `D:\updates\primary\UnprocessedESFiles` separate; do not point classic ES/TS jobs there.

Turn on the file copy in **Copy submitted files to the other web server** before either import job is enabled. A file dropped on one website must already be in the other website's inbox when that side's job runs.

Create both mail jobs disabled. `Email Queue micsprod` reads the production queue and sends only for submissions made on the production website. `ReMics Email Queue` reads `ReMicsDev.adm.t_EmailQueue_local`. Create that second job with [sql/remicsdev-build/04_ReMicsEmailQueue.sql](sql/remicsdev-build/04_ReMicsEmailQueue.sql) and leave the flags at 0. That run does not send mail. Do not create `AlertMailProfile` here, and do not start the job. The profile and the one-message test are step 9. A file copied to the other server must not produce a second message. The `micsprod` mail job gets its own one-row test only after you decide that job is ready. It is not part of step 9.

Create `ReMics ProcessTSFile` and `ReMics ProcessESFileSQL` (and `ProcessESFileSQL micsprod` / `ESLoad - Production - AllInOne` if production has no ES loader yet). Leave the existing `micsprod` import jobs in place. `ReMics User Tables Reconcile` is already on this instance and stays disabled. Its post-move test is step 8. The classic RelInbox import jobs stay disabled until **step 10** (after the website is on `ReMicsDev` and one Transfer has been walked through RelInbox).

## 7. Point the website at ReMicsDev

Edit **live** `D:\inetpub\remicsdev\mics\web.config` (and System DSN `remicsdev`) in the **same stopped window** as the join / pool identity change — not before. Repo copy: [config/remicsdev/mics/web.config](../../config/remicsdev/mics/web.config). Retype `ADKey` from the password store; do not paste secrets into docs.

### Before → after (cutover)

| Key / object | Before (today) | After (cutover) |
|--------------|----------------|-----------------|
| `SQL_INSTANCE` | `EC2AMAZ-9DKDM82\REMICS_DEV` | `WIN-P1HBPCLS6V4\PRODSQL` |
| System DSN `remicsdev` | → REMICS_DEV / `remicsdev` | → PRODSQL / **`ReMicsDev`** (DSN **name** stays `remicsdev`) |
| `ODBC_DSN` | `remicsdev` | unchanged |
| `DBName` | `remicsdev` | unchanged (SQL accepts it as `ReMicsDev`) |
| `UseDbAuth` | `true` | unchanged |
| `ADDomain` | `CLOUDMICSDEV` | `CLOUDMICSPROD` |
| `ADUser` | `cloudmicsdev\FCSAAccountOperator` | `cloudmicsprod\FCSAAccountOperator` (or whatever prod account you settle) |
| `ADKey` | (dev password) | retype prod account password |
| `ADConnectionString` | `LDAP://WIN-1JI6S8U2NQ9.cloudmicsdev.ca/CN=Users,DC=cloudmicsdev,DC=ca` | `LDAP://WIN-BICBDCV88UR.cloudmicsprod.ca/CN=Users,DC=cloudmicsprod,DC=ca` |
| `SiteName` / `SiteNameLocal` | `http://remicsdev.cloudmicsdev.ca/mics/` | `http://remicsdev.cloudmicsprod.ca/mics/` |
| `SiteDomain` | `remicsdev.cloudmicsdev.ca` | `remicsdev.cloudmicsprod.ca` |
| `EmailRedirectAllTo` | empty | set `jscott@fcsa.ca` for the parallel window (safety) |
| `EmailQueueTable` | `adm.t_EmailQueue_local` | unchanged |
| `EmailAttachStagingUncRoot` | `\\IIS-REMICS-PROD\MicsEmailStaging` | unchanged |
| `IISServerName` | `\\IIS-REMICS-PROD\REMICS-` | unchanged |
| App pool identity | `CLOUDMICSDEV\IISReMicsSer` | `CLOUDMICSPROD\IISReMicsSer` |

**URL cross-links still on `cloudmicsdev.ca` (decide at cutover, not blockers for SQL):** `SiteNameRemote`, `DevUrl`, `TestUrl`, `ProdUrl`, `ProdUrl2`, `ImportUrl`, `HelpUrl`. `Remote_server` stays `WIN-V9206VTNL3J` (live MICS web `.104`) unless you intentionally change it. `LoginTitle` can stay or say Cloudmicsprod.

Sign-in names `import` and `venn2` look for `remicsimport`. `hulme2` looks for `remicsproddev`. Those DBs are not copied — those three names will fail. Ordinary test users stay on `ReMicsDev`.

### How to test (what works when)

**Do not** flip `SQL_INSTANCE` / DSN / pool to PRODSQL while the box is still on `cloudmicsdev` — the pool account cannot use PRODSQL until the `CLOUDMICSPROD\IISReMicsSer` login exists, and after join the old account cannot log on.

| When | Test | Pass looks like |
|------|------|-----------------|
| **Now (pre-join)** | Document this table; confirm DNS name `remicsdev.cloudmicsprod.ca` is ready on the DC; confirm password store has the prod `ADUser`/`ADKey` | Paper + DC record only |
| **Now** | From server 39, TCP to PRODSQL (after join you will use prod DNS; today you may only reach SQL by IP/hosts if allowed) | Optional connectivity only — not a site test |
| **Cutover window, after login+DSN+config+pool** | Recycle `remicsdevapp`; browse `http://remicsdev.cloudmicsprod.ca/mics/` (or IP binding); sign in as a normal UseDbAuth user (e.g. `rctl1`) | Login page loads; validate succeeds; home/menu not empty |
| Same window | In SSMS on PRODSQL: `SELECT SUSER_SNAME()` style check — or from site, open a known table page | Rows from **`ReMicsDev`**, not REMICS_DEV |
| Same window | Queue a no-op or read `adm.t_EmailQueue_local` | Empty or only intentional test rows; no flood |
| After step 9 | One Email Queue test to `jscott@fcsa.ca` | `sentYN=Y` |
| After step 10 | One ES → `ReMics ProcessESFileSQL`; one TS → `ReMics ProcessTSFile` | Both `CompletedYN=Y` on `ReMicsDev` |

**Rollback:** restore prior `web.config` from the pre-edit copy, restore DSN to REMICS_DEV, pool back only if the machine is still (or again) on a domain that can log that account on — prefer the EC2 snapshot plan in step 5.

## 8. Test ReMics User Tables Reconcile

Do this after step 7, when the website is using `ReMicsDev` on `WIN-P1HBPCLS6V4\PRODSQL`. The job is already there and disabled. A dry run before the move only sees the copied database. This test sees the database the moved site is writing.

1. In SSMS on `WIN-P1HBPCLS6V4\PRODSQL`, open [sql/remicsdev-build/03_UserTablesReconcileReMicsDev.sql](sql/remicsdev-build/03_UserTablesReconcileReMicsDev.sql).
2. Leave `@EnableJob = 0`, `@StartJob = 0`, and `@RunDryTest = 1`. Run it. Read `deleted_orphans`, `inserted_missing`, and `updated_validstat`. That pass writes a `DRY` row and does not change `web.user_tables`.
3. When those counts are the housekeeping you expect, set `@RunDryTest = 0` and `@StartJob = 1`. Run it once. The job stays disabled. This starts it one time.
4. Read the new row in `ReMicsDev.web.user_tables_reconcile_run`. `mode` must be `LIVE`. Read the matching rows in `web.user_tables_reconcile_log`.
5. Leave the job disabled if that row is wrong. Set `@EnableJob = 1` only when 02:30 should run every night. Do not enable it before step 7.

## 9. Set up AlertMailProfile and test ReMics Email Queue

Do this after step 7, on `WIN-P1HBPCLS6V4\PRODSQL`. Database Mail is already on. This step adds the profile the `ReMicsDev` job uses. It does not change `FCSA Mail Profile`, `SES`, or `SESProd`.

1. In SSMS, Management, Database Mail. If Database Mail is off, turn on Database Mail XPs. Leave the existing profile and its two accounts as they are.
2. Configure Database Mail, Manage Database Mail accounts and profiles, Create a new profile. Profile name: `AlertMailProfile`.
3. Add a new account on that profile. Account name: `SES_AGENT_ACCOUNT`. E-mail address and display name: `mics@fcsa.ca`. Server name: `email-smtp.ca-central-1.amazonaws.com`. Port: `587`. Check "This server requires a secure connection". Basic authentication. Type the Amazon SMTP user and password in the wizard. Do not write them into a file in this project.
4. Manage profile security. Private profiles. Check `AlertMailProfile` for `CLOUDMICSPROD\SQLAgentService`. Do not make the profile public.
5. Confirm `\\IIS-REMICS-PROD\MicsEmailStaging` grants read to `CLOUDMICSPROD\SQLAgentService`. The test message below has no attachment. Real mail later does, and the job then deletes that staging folder with `xp_cmdshell`. Leave `xp_cmdshell` off for this test.
6. Confirm `ReMicsDev.adm.t_EmailQueue_local` exists and that you are willing to see every unsent row. The script will not send if any unsent row is not the test message.
7. Open [sql/remicsdev-build/04_ReMicsEmailQueue.sql](sql/remicsdev-build/04_ReMicsEmailQueue.sql). Leave `@EnableJob = 0`, `@InsertTestRow = 0`, and `@StartJob = 0`. Run it. `alert_mail_profile_exists` must be 1. Read the unsent grid.
8. Set `@InsertTestRow = 1` and run again. That inserts one row to `jscott@fcsa.ca`, subject `ReMics Email Queue test`, with no attachment.
9. Set `@InsertTestRow = 0` and `@StartJob = 1`. Run once. The job stays disabled. This starts it one time. It refuses to start when another unsent row is present.
10. When the job finishes, that row's `sentYN` is `Y` and one message is in `jscott@fcsa.ca`. If it is `E`, or no message arrives, leave `@EnableJob = 0` and stop.
11. Set `@EnableJob = 1` only when every 2 minutes should send `ReMicsDev.adm.t_EmailQueue_local`. Do not enable it in the same sitting as the test.

## 10. Enable classic RelInbox import jobs

Do this **after** step 7 (website on `ReMicsDev` / `CLOUDMICSPROD`). remicsdev RelInbox prep through Phase 5 is in [phase1-classic-relinbox-plan.md](phase1-classic-relinbox-plan.md). Transfer already drops into `\\IIS-REMICS-PROD\Updates\TSFiles\RelInbox` and `...\ESFiles\RelInbox`.

Both **`ReMics ProcessESFileSQL`** and **`ReMics ProcessTSFile`** run on **PRODSQL**, write **`ReMicsDev`**, and read only this server’s RelInbox. Do not enable `ProcessTSFileSQL` on `REMICS_DEV` for the moved site.

### Preconditions (same sitting)

1. Confirm RelInbox has no unintended `.txt` backlog. Keep `D:\updates\TSFiles\_phase4-held` out of RelInbox.
2. Confirm no stuck `ActiveWorkingFileYN='Y'` in `ReMicsDev` (`t_ProcessingFilesListES` / `t_ProcessingFilesListTS`).
3. After the join, confirm `\\IIS-REMICS-PROD\Updates` grants Change/Modify to `CLOUDMICSPROD` accounts used by PRODSQL `xp_cmdshell` (`SQLService`) and the pool (`IISReMicsSer`). Re-grant if the share still only lists `CLOUDMICSDEV\...`.
4. Confirm `exportForUpdate` still writes RelInbox (not `primary\UnprocessedESFiles`). MeUpdate / `Remicsdev Update Queue Local` stays **off** unless you deliberately want rewrite MeUpdate competing for files.
5. Confirm both `ReMics Process*` jobs: inbox UNC is `\\IIS-REMICS-PROD\Updates\...\RelInbox`, step database is **`ReMicsDev`**, no `cloudmicsdev` / `.67` / `REMICS_DEV` paths.

### Enable order

1. **One ES Transfer** on the moved website (or fixture into `ESFiles\RelInbox`). On PRODSQL, `sp_start_job` `ReMics ProcessESFileSQL` while still disabled. Expect `CompletedYN='Y'`, RelCompleted, inbox empty. Then `@enabled = 1`.
2. **One TS Transfer** (or fixture) into `TSFiles\RelInbox`. On PRODSQL, `sp_start_job` **`ReMics ProcessTSFile`** the same way (writes `ReMicsDev`). Then enable it. Do not use `_phase4-held` or any `cloudmicsdev` backlog path.
3. Production `.104` AllInOne / `ProcessTSFile` stay separate (production website → `micsprod`).
4. Leave `Remicsdev Update Queue Local` disabled unless MeUpdate on `primary` is required again.

Do not enable classic RelInbox jobs when they are first created. Do not enable them in the same sitting as the first failed Transfer.

## 11. Compare, then run the PDF files

Read-only compare on the 2014 server: tables, columns, views, procedures, and row counts. They will not match. The report is a difference list. It does not change `micsprod`.

PDF runs use the same input file and the same project code. Keep `.ES_EXPORT` or `.TS_EXPORT`, plus `.ERR`, `.CASEDET`, and `.STUDY`.

- On `ReMicsDev`, run from this server with the programs in `D:\develbat`.
- On `micsprod`, wait until you say so. One project production already uses for tests. That run writes working tables in that project. No Agent job is turned on to do it.
- Write down which program file produced each PDF. The production copy is still build `230502-1201`. This server's copy is newer. A different PDF is not automatically a data problem.

Then: sign in, import one TS file, import one ES file, run one TS PDF, run one ES PDF, and confirm the job log is not error 1314 or 1385. Those two numbers mean the four rights did not apply. ISED stays out of this cycle. Prefer finishing **step 10** first when those imports are classic Transfer → RelInbox.

## Still to refine

Progress and production findings from the 2026-11-27 verifies: [prod-domain-move-status-2026-11-27.md](prod-domain-move-status-2026-11-27.md).

### Prep verify 2026-11-27 (`00_VerifyReMicsDevPrep.sql` on PRODSQL)

| Check | Result |
|-------|--------|
| Item 1 clone/overlay | **Done (schema).** `LIKELY_CLONE_PLUS_OVERLAY`. `ReMicsDev` ONLINE, ~46000 MB, collation `Latin1_General_CI_AI` matches instance and `micsprod`. 3987 user tables, 0 `ft_`/`fe_`/… file tables, `web.user_tables` 1140 rows. Queue tables present, **0 rows**. |
| Disk | Plenty free (D ~864 GB, others similar). Not a gate. |

### Remaining prep verify 2026-11-27 (`00b_VerifyRemainingPrep.sql` on PRODSQL)

Checklist and detail grids agree. Summary:

| Item | Status | Notes |
|------|--------|-------|
Superseded by `05` APPLY `PASS` and the clarified target shape — see [prod-domain-move-status-2026-11-27.md](prod-domain-move-status-2026-11-27.md).

### Still open before cutover

See status doc **What remains before cutover**. Highlights: item 11; apply [`09_TsipCompare.sql`](sql/remicsdev-build/09_TsipCompare.sql) disabled on PRODSQL; cutover paper (DNS / password store). Items 1–3 / `07` / `08` closed. Do not flip live `web.config` yet.

Do not re-clone `ReMicsDev` unless you mean a full reload. Final row refresh stays inside the stopped cutover window.
