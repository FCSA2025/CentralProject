# Move the website server into cloudmicsprod

Working plan, including Phase 0: [prod-domain-move-plan.md](prod-domain-move-plan.md).

**Status:** Draft, saved 2026-11-06. Refine later. Nothing in this document has been done on the production domain. No account, database, job, or domain join has been created. The read-only scripts named below are not written yet.

You are the domain admin for this work. The steps below are the ones you click yourself.

Two computers:

- This website server. Confirmed today: short name `IIS-REMICS-PROD`, full name `IIS-REMICS-PROD.cloudmicsdev.ca`, IP `10.0.0.39`, domain `cloudmicsdev.ca`. Its only DNS server is `10.0.0.131`. From here, Windows cannot see `cloudmicsprod` (`nltest` returns "no such domain"). That is expected until the DNS change in the join steps.
- The production SQL computer. SQL Server 2014 SP3, version `12.0.6024.0`, on Windows Server 2012 R2. Database `micsprod` is already there. We still need the name you type in SQL Server Management Studio. The first script on that computer prints it.

The development database is on a different, newer SQL Server. Confirmed today: `EC2AMAZ-9DKDM82\REMICS_DEV` is SQL Server 2022 (`16.0.4175.1`) on Windows Server 2022. A backup from SQL Server 2022 cannot be restored onto SQL Server 2014. `ReMicsDev` is created empty, the tables and procedures are scripted for SQL Server 2014, and the rows are copied.

`remicsdev` and `ReMicsDev` are the same name to SQL Server. `micsprod` is a different database. Nothing in this plan replaces it.

## Environment facts (2026-11-06)

Checked from this website server, plus what you confirmed about production. The production SQL computer's own name is still unknown. This website server cannot see that domain, so the rest has to be printed from the SQL Server 2014 computer.

### Production, confirmed by you

- Domain name: `cloudmicsprod`. You are the domain admin for this move.
- Database `micsprod` is on that domain, on the SQL Server 2014 instance.
- SQL Server version, as reported by that instance:

```text
Microsoft SQL Server 2014 (SP3) (KB4022619) - 12.0.6024.0 (X64)
Sep  7 2018 01:37:51
Copyright (c) Microsoft Corporation
Standard Edition (64-bit) on Windows NT 6.3 <X64> (Build 9600: ) (Hypervisor)
```

- `12.0.6024.0` is SQL Server 2014 Service Pack 3. Standard Edition. 64-bit.
- `Windows NT 6.3` build `9600` is Windows Server 2012 R2, 64-bit. `Hypervisor` means the computer is a virtual machine.
- Mail on that SQL Server is not set up the same way as development. How it sends mail has not been printed yet. Do not assume it has Database Mail profile `AlertMailProfile`.

Older notes in this repo say "the 2012 server" for the `TpRunTsip` build `230502-1201`, and "the 2014 server" for the two `CASEDET` files. The version string above is the database computer: Windows Server 2012 R2 running SQL Server 2014. We have not yet proved that this is the same computer as the one that runs that `TpRunTsip` build. The read-only check prints the computer name so we can line them up.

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

A backup made by SQL Server 2022 cannot be restored onto SQL Server 2014. That is why `ReMicsDev` is created with scripts set to SQL Server 2014, and the rows are copied. SQL Server 2014 also cannot run `CREATE OR ALTER`.

### This website server, queried today

- Short name `IIS-REMICS-PROD`. Full name `IIS-REMICS-PROD.cloudmicsdev.ca`. IP `10.0.0.39`.
- Domain `cloudmicsdev.ca`.
- The only DNS server on the network card `Ethernet 3` is `10.0.0.131`.
- Asking Windows for a `cloudmicsprod` domain controller fails: `nltest` status `1355` (`ERROR_NO_SUCH_DOMAIN`). This computer cannot see the production domain until the DNS change in the join steps.

### Not known yet

These come from the read-only check on the SQL Server 2014 computer. Do not guess them.

- The computer name, and the instance name you type in SQL Server Management Studio.
- The domain controller's name and IP address.
- The part of a production computer name after the dot. Development uses `.cloudmicsdev.ca`. Production may be `.cloudmicsprod.ca`. The check prints it.
- Whether Database Mail is turned on, and the profile names already there.
- The account that runs SQL Server Agent on that computer.
- Free disk space on the drive that holds `micsprod`, compared with the size of `remicsdev`.
- Which Agent jobs already run there. Production billing jobs must not be created a second time.

## What "full computer name" means

The short name is `IIS-REMICS-PROD`. The full name adds the domain after a dot: `IIS-REMICS-PROD.cloudmicsdev.ca`. After the move the short name stays. The part after the dot changes. You will read that ending from the domain controller in the first production step. Do not guess it.

## What we already learned on this server

Development SQL Agent runs as `CLOUDMICSDEV\SQLAgentService`. SQL Server itself runs as `CLOUDMICSDEV\SQLService`.

Database Mail on the development SQL Server, which is the setup we copy:

- Profile name: `AlertMailProfile`
- Mail account name: `SES_AGENT_ACCOUNT`
- From address: `mics@fcsa.ca`
- SMTP server: `email-smtp.ca-central-1.amazonaws.com`, port `587`, encrypted
- The sign-in for that SMTP server is an Amazon key stored inside SQL Server. Leave it there. Do not copy it into a document, a ticket, or this plan. When the 2014 server needs it, you type it into the Database Mail wizard on that server.

Three mail jobs are turned on today, all reading the same development database: `Email Queue`, `Email Queue Local`, and `Email Queue39`. Porting all three would send every message three times. We port one.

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

Create these on the 2014 server only after its own job list is printed, and only under new names so they cannot replace a job that is already there. Each one runs in `ReMicsDev` only.

- `Email Queue ReMicsDev`. One mail job. Reads `ReMicsDev.adm.t_EmailQueue_local`. Uses Database Mail profile `AlertMailProfile`. Schedule every 2 minutes. This is the parallel mail path. It does not read `micsprod`.
- `ProcessESFileSQL ReMicsDev`. The eight steps that load an earth-station file. The folder it reads today is on this website server (`\\10.0.0.39\d$\updates\primary\UnprocessedESFiles`). Keep that same folder. Do not point it at a production inbox.
- `User Tables Reconcile ReMicsDev`. Nightly housekeeping for the website database. Daily at 02:30.

Leave these on the development SQL Server. Do not create them on the 2014 server:

- `acctw_HarvestDailyUsage`, `acctw_NightlySnapshots`, `acctw_MonthClose`. Production already runs its own copies against `micsprod`. A second copy would write the billing tables twice.
- `Index Rebuild Micsprod`, `Updating Usage And Spectrum Data`, `Restore Micsprod From Prod Fridays`, `Refresh ReMicsDev From micsprod Manual`. They target `micsprod` or they refresh one database from the other.
- Every `BACKUP` and `DBCC` job. Those belong to the development instance.
- `Email Queue` and `Email Queue39`. Same mail as `Email Queue Local`. One job is enough.
- `ProcessTSFile`. It is already off, and it targets `micsprod`.
- `ProcessTSFileSQL`, `MtoTLAML`, `TtoMLAML`, `Generate MicsId`. They run in a different database, `ReMicsProd`, not in the website database. They stay where they are unless you later decide to copy `ReMicsProd` too.
- `RemIcs Gate F Regression`. It is a test job and it also sends mail. Leave it off the 2014 server for this move.

The website's update-queue task is a Windows scheduled task on this server (`Remicsdev Update Queue Local`), not a SQL Agent job. Recreate that task after the join, with the new account. Do not create a SQL Agent job that remote-controls this server.

## Mail, in parallel

Database Mail is a feature of the SQL Server program. It is not stored inside `ReMicsDev` or `micsprod`. Copying tables does not copy it. The 2014 server does not send mail the way this development server does, so we add the development setup beside whatever the 2014 server already uses.

Rules:

- Print the 2014 server's mail profiles before you click anything. If a profile named `AlertMailProfile` already exists, stop. Do not edit it. We will pick another name.
- If Database Mail is turned off, the wizard will offer to turn it on. Turning it on does not change `micsprod`. Say yes only after the profile list is empty or clearly unrelated.
- Add a new mail account with the same SMTP server, port, encryption, and from address as above. Type the Amazon key and password in the wizard. Do not save them in a file in this project.
- Add profile `AlertMailProfile` and put that account in it. In profile security, allow the SQL Agent account (the 2014 diagnostic prints the account name). Do not make it available to every database user.
- Create table `adm.t_EmailQueue_local` inside `ReMicsDev` if the schema script did not already create it. Copy the table shape. Do not copy the rows. Old unsent rows would go out again when the new job starts.
- Keep `EmailRedirectAllTo` as `jscott@fcsa.ca` until you say otherwise, so a test cannot email a customer.
- The new job stays disabled until one hand-inserted test row to `jscott@fcsa.ca` succeeds.
- The SQL Agent account on the 2014 server must be allowed to read `\\IIS-REMICS-PROD\MicsEmailStaging`. Today the development Agent account is `CLOUDMICSDEV\SQLAgentService`. The 2014 account will be a `cloudmicsprod` account. You grant the share after this website server has joined the domain.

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
  mailJob["6. Database Mail and the one mail job, still disabled"]
  website["7. Point the website at ReMicsDev"]
  compare["8. Compare, then ES and TS PDFs"]
  diag2014 --> buildDb --> reviewProc --> adAccount --> joinBox --> mailJob --> website --> compare
```

## 1. Read-only check on the SQL Server 2014 computer

Do this on the production SQL computer, the one where you already open `micsprod`. This website server cannot see that domain, so the commands have to run there. Sign in, open PowerShell, and paste the script the runbook will contain. It only reads. It prints:

- The computer name, and the name you use in Management Studio.
- `SELECT @@VERSION`, to confirm it is still `12.0.6024.0`.
- The domain controller name and its IP address (`nltest /dsgetdc:cloudmicsprod`). Write both down. You remote-desktop to that controller for the account and DNS steps.
- The domain ending, the part after the dot.
- Every SQL Agent job name, whether it is enabled, and which database each step uses. If `Email Queue` or `AlertMailProfile` already appears, we stop and look before adding ours.
- Database Mail profiles and SMTP server names. The script does not print passwords or Amazon keys.
- The account that runs SQL Server Agent.
- How big `micsprod` is, and how much free disk is on the drive that holds it. `remicsdev` size is read from the development server and compared. Stop if free space is not comfortably larger than `remicsdev`.

## 2. Create ReMicsDev and copy the rows

Still before the join. The website keeps running against the development database while you do this.

1. In Management Studio, connect to the 2014 server. Create a database named `ReMicsDev`. Do not click `micsprod`.
2. Connect to `EC2AMAZ-9DKDM82\REMICS_DEV`. Right-click `remicsdev`, Tasks, Generate Scripts. Choose tables, views, stored procedures, and functions. In Advanced, set Script for Server Version to SQL Server 2014. Script the structure only. Do not script the rows as INSERT statements.
3. Search the file before you run it. Remove any `CREATE USER` or `CREATE LOGIN` for `CLOUDMICSDEV`. Replace `CREATE OR ALTER` with drop-then-create. SQL Server 2014 cannot run `CREATE OR ALTER`. Remove any batch that names `micsprod`, `remicsimport`, `remicsproddev`, or `ReMicsProd`. Those get listed in the procedure review instead of being created.
4. Run the cleaned file in `ReMicsDev`. Schemas and tables first. Then views, functions, and procedures. Write down each batch that fails and keep going only when the next object does not depend on it.
5. Copy rows with the Import and Export wizard, or the table-by-table copy in the runbook. Source `remicsdev` on the development server. Destination `ReMicsDev`. Keep identity values. Skip `adm.t_EmailQueue_local` and `adm.t_EmailQueue`. Turn foreign keys off for the copy, then back on. Write down every table whose row count differs.

## 3. Read the eight procedures

Run the review query from the runbook against `ReMicsDev`. Mark each object Fine, Edit, or Uses `xp_cmdshell`, using the rules above. Do not enable a job that calls an object you have not marked.

## 4. Create the account, the policy, and the browser name

Do this on the domain controller whose name step 1 printed. Remote desktop to it. These clicks are Windows Server tools. If a menu is missing, say so and we install that one tool. Do not install anything else.

Write the new account's password in your password store. Do not put it in the runbook.

**New user**

1. Start, Administrative Tools, Active Directory Users and Computers.
2. In the left pane, right-click the domain name, New, Organizational Unit. Name it `MICS IIS`. Leave "Protect container from accidental deletion" checked.
3. Right-click `MICS IIS`, New, User.
4. Full name: `IIS ReMics Service`. User logon name: `IISReMicsSer`. Next.
5. Set the password. Uncheck "User must change password at next logon." Check "Password never expires." Next, Finish.
6. The account you will type later is `CLOUDMICSPROD\IISReMicsSer`.

**The four rights**

This policy must be attached only to the `MICS IIS` folder. If you attach it to the whole domain, every server receives it.

When you add an account to a right in Group Policy, Windows uses your list as the whole list for that right on computers in that folder. So you add both `CLOUDMICSPROD\IISReMicsSer` and `Administrators` to each right. You do not add Domain Users.

1. Start, Administrative Tools, Group Policy Management. If it is not there: Server Manager, Add Roles and Features, keep clicking Next until Features, check Group Policy Management, Install.
2. Right-click the `MICS IIS` folder, "Create a GPO in this domain, and Link it here." Name it `MICS IIS Server Rights`.
3. Right-click that new policy, Edit.
4. Open Computer Configuration, Policies, Windows Settings, Security Settings, Local Policies, User Rights Assignment.
5. For each of these four, double-click, check "Define these policy settings," and add `CLOUDMICSPROD\IISReMicsSer` and `Administrators`:
   - Impersonate a client after authentication
   - Replace a process level token
   - Adjust memory quotas for a process
   - Log on as a batch job
6. Close the editor.

**Browser name**

1. Start, Administrative Tools, DNS.
2. Expand the server, Forward Lookup Zones, and click the zone step 1 named (expected to look like `cloudmicsprod.ca`).
3. Action, New Host (A or AAAA).
4. Name: `remicsdev`. IP address: `10.0.0.39`. Do not check the reverse-lookup box. Add Host.
5. The name you will put in the website config is `remicsdev.` plus the zone name. Leave every existing `micsprod` name alone.

## 5. Join this website server

On this server, before you change anything: take an EC2 snapshot. Test a local administrator password that is not a domain account. Write down the current DNS server, which is `10.0.0.131`. Restoring the snapshot is the way back.

1. Control Panel, Network and Sharing Center, Change adapter settings.
2. Right-click Ethernet 3, Properties, Internet Protocol Version 4, Properties.
3. Set the first DNS server to the domain controller IP from step 1. Leave `10.0.0.131` as the second DNS server for now, so this box can still find the development SQL Server during the copy.
4. System, Computer name, Change. Select Domain. Type `cloudmicsprod`. If Windows says it cannot find the domain, type the dotted name from step 1 instead.
5. Sign in with your `cloudmicsprod` administrator account. Restart when asked. Do not rename the computer.
6. After the restart, on the domain controller, Active Directory Users and Computers, open the Computers folder, and drag `IIS-REMICS-PROD` into `MICS IIS`.
7. On this server, open PowerShell and run `gpupdate /force`, then restart once more.
8. In IIS Manager, Application Pools, `remicsdevapp`, Advanced Settings, Identity, Custom account, `CLOUDMICSPROD\IISReMicsSer` and the password. If Windows asks to grant "Log on as a service," click Yes.
9. Recreate the scheduled task `Remicsdev Update Queue Local` so it runs as that same account.

`remicstest` and any other site still using `CLOUDMICSDEV\IISReMicsSer` gets the new account or is stopped in this same sitting.

## 6. Turn on parallel mail

After the join, grant `\\IIS-REMICS-PROD\MicsEmailStaging` read permission to the 2014 SQL Agent account. Then create the Database Mail account and profile as in the Mail section, create job `Email Queue ReMicsDev` disabled, insert one test row addressed to `jscott@fcsa.ca`, enable the job, and confirm that one message arrives. Disable it again if the message does not arrive, and stop.

Then create `ProcessESFileSQL ReMicsDev` and `User Tables Reconcile ReMicsDev`, both disabled, and enable them only after you have read their step text and confirmed the database name is `ReMicsDev`.

## 7. Point the website at ReMicsDev

Edit `D:\inetpub\remicsdev\mics\web.config` in the same sitting as the join.

- `SQL_INSTANCE` becomes the 2014 name from step 1.
- `DBName` stays `remicsdev`.
- ODBC Data Sources, System DSN `remicsdev`, server becomes the 2014 name, database `ReMicsDev`. Leave the DSN name as `remicsdev`.
- `ADDomain` becomes `CLOUDMICSPROD`. `ADUser` and the Active Directory connection change from `WIN-1JI6S8U2NQ9.cloudmicsdev.ca` to the domain controller step 1 named. `UseDbAuth` stays `true`.
- `SiteName` and `SiteDomain` become the browser name from step 4. `IISServerName` and `EmailAttachStagingUncRoot` stay on `\\IIS-REMICS-PROD\...`.

Sign-in names `import` and `venn2` look for a database `remicsimport`. `hulme2` looks for `remicsproddev`. Those databases are not being copied. Those three names will fail. Ordinary test users stay on `ReMicsDev`.

## 8. Compare, then run the PDF files

Read-only compare on the 2014 server: tables, columns, views, procedures, and row counts. They will not match. The report is a difference list. It does not change `micsprod`.

PDF runs use the same input file and the same project code. Keep `.ES_EXPORT` or `.TS_EXPORT`, plus `.ERR`, `.CASEDET`, and `.STUDY`.

- On `ReMicsDev`, run from this server with the programs in `D:\develbat`.
- On `micsprod`, wait until you say so. One project production already uses for tests. That run writes working tables in that project. No Agent job is turned on to do it.
- Write down which program file produced each PDF. The production copy is still build `230502-1201`. This server's copy is newer. A different PDF is not automatically a data problem.

Then: sign in, import one TS file, import one ES file, run one TS PDF, run one ES PDF, and confirm the job log is not error 1314 or 1385. Those two numbers mean the four rights did not apply. ISED stays out of this cycle.

## Still to refine

Saved here so the next session can continue. Not started:

- The read-only script you paste on the SQL Server 2014 computer (domain controller, jobs, Database Mail, Agent account, free disk).
- The schema script and table-by-table row copy that creates `ReMicsDev` and never writes to `micsprod`.
- The read-only compare of tables, views, procedures, and row counts.
- A line-by-line read of the eight procedures before any new job is enabled.

No domain join, no new database, and no `web.config` edit until that 2014 printout is back and you open the work window.
