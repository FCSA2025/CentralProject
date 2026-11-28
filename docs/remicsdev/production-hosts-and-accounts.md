# Production hosts and service accounts

**Confirmed:** 2026-11-25 from `PRODSQL` probes (`xp_cmdshell`, `nbtstat`, `nslookup`, `dir` of Inetpub) and the enabled `acctw_CaptureUserDirDisk` job.  
**Related:** [Production domain move](prod-domain-move.md), [acctw README](accounting-source-data/acctw/README.md), [Environments & URLs](environments-and-urls.md).

This note separates the **live production MICS web host** from the **development IIS box** that is being moved into `cloudmicsprod`. Older docs that only name `IIS-REMICS-PROD` / `10.0.0.39` are describing the development website, not the production userdirs host.

---

## Three production-side machines

| Role | Short name | IP | Notes |
|------|------------|----|--------|
| Production SQL | `WIN-P1HBPCLS6V4` | `10.0.0.253` (seen as the SQL host that ran the probe) | Instance `WIN-P1HBPCLS6V4\PRODSQL`. SQL Server 2014 SP3. Database `micsprod`. |
| Production domain controller | `WIN-BICBDCV88UR` | `10.0.0.85` | Forest `cloudmicsprod.ca`, NetBIOS `CLOUDMICSPROD`. |
| **Live production MICS web** | `WIN-V9206VTNL3J` | `10.0.0.104` | Confirmed 2026-11-25. Holds `D:\Inetpub\micsprod\...`. |

Do not use placeholders such as `\\WEBSERVER\...`. The production web IP is `10.0.0.104`.

---

## Live production web server (`10.0.0.104`)

| Fact | Value |
|------|--------|
| IP | `10.0.0.104` |
| NetBIOS (nbtstat) | `WIN-V9206VTNL3J` on `CLOUDMICSPROD` |
| DNS name from DC `10.0.0.85` | `ip-10-0-0-104.ca-central-1.compute.internal` only (no friendly `micsprod` A record from that probe) |
| Matches | Dev `web.config` `Remote_server` / `ProdUrl2` host name `WIN-V9206VTNL3J` |

### Inetpub layout

Under `D:\Inetpub` on that host:

| Folder | Role |
|--------|------|
| `micsprod` | **Live production site.** Contains `mics\userdirs` and `UsedirsArchive`. |
| `mics2` | Separate tree. `mics2\mics\userdirs` contains only `rctl`. **Do not scan for accounting disk.** |
| `wwwroot` | Present. Not used for userdirs accounting. |
| `mics` | **Does not exist.** Paths like `...\Inetpub\mics\mics\userdirs` fail. |

### Userdirs path (canonical)

```text
D:\Inetpub\micsprod\mics\userdirs\{operator}\{micsid}\...
```

UNC used from `PRODSQL` (admin share):

```text
\\10.0.0.104\d$\Inetpub\micsprod\mics\userdirs
```

Operator folders seen under that root include (non-exhaustive):  
`abccom`, `aliant`, `bchy`, `bell`, `bmce`, `bragg`, `compa`, `comph`, `dbo`, `dnd`, `fcsa`, `fmda2`, `frfas`, `frfcs`, `frse`, `ftrain`, `glw`, `hulme`, `hyone`, `hyqu`, `jscott`, `micsprod`, `mts`, `navi`, `nono`, `nttel`, `nwt`, `ont`, `rctl`, `sbekhsat`, `shaw`, `stel`, `tbay`, `teksavy`, `tels`, `terago`, `tlusab`, `tlusbc`, `tlusmc`, `tlusqc`, `vdtr`, `venn`, `wireie`, `xci`, `zayo`.

`bchy` accounts include `bchy1`–`bchy8` plus `stel5`. Live study files also record paths under `...\userdirs\bchy\bchy6\...` and `...\compa\compa4\...`.

---

## Not the live production web host

| Name | IP | Domain | Role |
|------|-----|--------|------|
| `IIS-REMICS-PROD` / `IIS-REMICS-PROD.cloudmicsdev.ca` | `10.0.0.39` | Still `cloudmicsdev` (join to `cloudmicsprod` is the domain-move work) | **Development** RemIcs website / inbox path in move docs. Email staging demo host. |

Inbox and email-staging paths next to `10.0.0.39` in the domain-move plan are for that development IIS box. They are not a substitute for `10.0.0.104` userdirs.

---

## Production SQL services and accounts

Queried on `PRODSQL` (2026-11-25):

| Service | Account | Status |
|---------|---------|--------|
| SQL Server (`PRODSQL`) | `CLOUDMICSPROD\SQLService` | Running |
| SQL Server Agent (`PRODSQL`) | `CLOUDMICSPROD\SQLAgentService` | Running |

### `xp_cmdshell` identity

`xp_cmdshell` is already enabled on production. Do not re-enable it in job scripts.

A sysadmin T-SQL Agent step that calls `xp_cmdshell` runs as the **SQL Server engine** account, not the Agent account:

```text
whoami → cloudmicsprod\sqlservice
```

So any UNC or local path that the disk-scan job must open needs share/NTFS rights for **`CLOUDMICSPROD\SQLService`**, not only `SQLAgentService`.

Agent-owned file jobs that do not use `xp_cmdshell` still use `CLOUDMICSPROD\SQLAgentService` (mail staging, inbox reads, etc.).

---

## Database names on `PRODSQL`

| Database | Purpose |
|----------|---------|
| `micsprod` | Live production accounting and classic tables. Monday restore to development copies this. |
| `ReMicsDev` | Parallel website database for the domain move. Not the restore source for accounting spreadsheets. |

Accounting disk capture and classic billing must write **`micsprod`** if the next weekly restore should carry the rows to development.

---

## User-directory disk job (production)

| Item | Value |
|------|--------|
| Script | `docs/remicsdev/accounting-source-data/acctw/09_userdir_disk.sql` |
| Job name | `acctw_CaptureUserDirDisk` |
| Enabled | Yes (confirmed after micsprod apply) |
| Schedule | Daily **00:20** (`active_start_time` 2000) |
| Step database | `micsprod` |
| Root | `\\10.0.0.104\d$\Inetpub\micsprod\mics\userdirs` |
| Tables | `acctw.userdir_file`, `acctw.userdir_daily` (own tables; does not touch `acct.fileStorage_temp` / classic DailyStorage) |
| Procedure | `acctw.CaptureUserDirDisk` — streams `xp_cmdshell` listing into temp tables; no listing file on disk |
| Default `@as_of_date` | Yesterday |
| Manual start | `EXEC msdb.dbo.sp_start_job @job_name = N'acctw_CaptureUserDirDisk';` |
| Manual stop | `EXEC msdb.dbo.sp_stop_job @job_name = N'acctw_CaptureUserDirDisk';` |

Do not start the job twice while a scan is running. A second successful run for the same `as_of_date` replaces that day rather than appending.

Access probe (read-only): `09a_userdir_access_test.sql`.

---

## Development contrast (this remicsdev box)

| Item | Development |
|------|-------------|
| SQL | `EC2AMAZ-9DKDM82\REMICS_DEV` (SQL Server 2022) |
| Engine account (xp_cmdshell) | `cloudmicsdev\sqlservice` |
| Agent account | `CLOUDMICSDEV\SQLAgentService` |
| Website | `IIS-REMICS-PROD` / `10.0.0.39` / `remicsdev` site |
| Userdirs example | `D:\Inetpub\remicsdev\mics\userdirs` |

Do not leave `acctw_CaptureUserDirDisk` enabled on the development Agent against a production UNC.

---

## Open / still to confirm on production

- Friendly DNS A record for the live web host (beyond the AWS internal name), if one exists outside the DC probe.
- Which scheduled task or Agent job launches `NewFeeModel.exe` at ~17:00 on month-end (fills `t_NFM_Monthly_Summary_RAW`; no T-SQL writer of `t_NewFeeModel_RPT` was found).
- Production TS/ES inbox UNC paths on `10.0.0.104` (domain-move copy steps still reference `10.0.0.39` for the development site).
