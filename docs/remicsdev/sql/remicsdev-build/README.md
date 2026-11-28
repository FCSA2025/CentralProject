# Build ReMicsDev on PRODSQL

Empty `ReMicsDev` already exists on `WIN-P1HBPCLS6V4\PRODSQL` (SQL Server 2014). Production cannot open port 1433 to development, so the shared copy and the website overlay are two separate scripts.

`scripts/Copy-MicsprodSharedToReMicsDev.ps1` and `scripts/Generate-RemicsDevOnlyOverlay.ps1` are superseded. Use the two scripts in this folder.

## 0. Verify prep status (SSMS on PRODSQL)

Open [`00_VerifyReMicsDevPrep.sql`](00_VerifyReMicsDevPrep.sql) on `WIN-P1HBPCLS6V4\PRODSQL` and run it (read-only). It reports whether `ReMicsDev` is empty or looks cloned/overlaid, collation vs `micsprod`, the eight review procedures, 2014 hazard hits, `ReMics*` jobs, and mail profiles.

**Verified 2026-11-27 on PRODSQL:** `inferred_status = LIKELY_CLONE_PLUS_OVERLAY`. Collation matches instance and `micsprod`. About 3987 user tables, 0 TS/ES file tables, queue tables present with 0 rows. Eight review objects present. `ReMics User Tables Reconcile` and `ReMics Email Queue` exist disabled. `AlertMailProfile` missing (step 9). No `ReMics ProcessESFileSQL` / `ReMics ProcessTSFile` yet. Do not re-run the clone unless you intend a reload (`@AllowNonEmpty = 1`).

**`00b` remaining prep 2026-11-27:** Checklist OPEN/MISSING matches detail grids. Procedure marks: EDIT `user_schema` (`CLOUDMICSDEV`), EDIT two `micsprod`-named procs, xp_cmdshell path review on five IO/select objects. Extra hazard: `dbo.build_mail_attachments` → `STRING_SPLIT`. AllInOne disabled with RelInbox UNC but UnprocessedESFiles in step text. Queues all 0. Pool login missing until cutover. Progress + production learnings: [prod-domain-move-status-2026-11-27.md](../prod-domain-move-status-2026-11-27.md).

## 0b. Fix outstanding prep (SSMS on PRODSQL)

[`05_FixOutstandingPrep.sql`](05_FixOutstandingPrep.sql) — `@Execute = 0` dry-run, then `@Execute = 1` to apply. Fixes `user_schema`, billing three-part `micsprod` refs, AssignReleaseType comment, `build_mail_attachments`/`STRING_SPLIT`, creates disabled `ReMics ProcessESFileSQL`, cleans AllInOne comment token. Prints a `VERIFY_COPY` block (Messages + Results) to paste back. Does not enable jobs, create `AlertMailProfile`, or create the pool login.

**Applied 2026-11-27 on PRODSQL:** `overall=PASS`.

## 1. Clone micsprod (SSMS on PRODSQL)

Open `01_CloneMicsprodToReMicsDev.sql` on `WIN-P1HBPCLS6V4\PRODSQL`. Set the query timeout to 0 (Tools, Options, Query Execution, SQL Server).

Leave `@Execute = 0` and run. The script only reads `micsprod` and fills session temp tables. Review the phase counts and any review rows.

Then set `@Execute = 1` and run again. It writes `ReMicsDev` only. Execute is refused on any other instance, because on development `RemicsDev` is the live website database. A reload drops user objects first. If `ReMicsDev` already has user tables, set `@AllowNonEmpty = 1`.

Tables are created with `SELECT * INTO`, then defaults, checks, keys, and indexes. Queue and logger tables are created empty. TS and ES user-file tables are not copied: `ft_*`, `fe_*`, `tp_*`, `tt_*`, and `te_*`. After the copy, `web.user_tables` rows for those files (`tabletype` 0, 5, and 417) are deleted. SDF tables (`su_*`) are still copied. During the load the database is set to SIMPLE recovery and the previous recovery model is restored afterwards. Clustered index builds need tempdb space.

A preview on the development copy of `micsprod` (2026-11-17, `@Execute = 0`) left out 18235 TS/ES file tables and copied 54 schemas, 3936 tables, 385 defaults, 1724 clustered keys, 19 nonclustered indexes, 95 procedures, 43 functions, 12 views, and 8 synonyms. Two procedures were flagged because their text names `micsprod`: `dbo.usp_ESImport` and `dbo.usp_CalculateBillingEstimateAndActual`.

## 2. Website overlay (SSMS on development, then paste on PRODSQL)

Open `02_DiffMicsprodToRemicsDev.sql` on `EC2AMAZ-9DKDM82\REMICS_DEV`. It compares `micsprod` with `RemicsDev`. `ReMicsProd` is the LAML database and does not hold the website objects. It refuses to run on `WIN-P1HBPCLS6V4\PRODSQL`. It does not change either database.

The script writes SQL files on that server, under `@OutDir` (`D:\Temp\ReMicsDevOverlay`). Objects stay in order. A new file starts when the next object would make the file larger than 100000 characters, and keys and indexes always start their own file. An object that is already larger than that stays whole, in its own file. Each key or index statement checks `sys.indexes` and does not run when that index name is already on the table. A primary key is also skipped when the table already has one. A clustered index is skipped when the table already has a clustered index. Each write to disk is 3500 characters, so a long procedure is not sent in one piece. `overlay_000_index.txt` lists the files. The last grid is the same list, with a UNC path for each file. Run the `.sql` files in name order on PRODSQL, current database `ReMicsDev`, after the clone. Each file is one batch and contains no `GO`. Each file turns `QUOTED_IDENTIFIER` and the other ANSI settings on so filtered indexes can be created. It stores `DB_NAME()` in `@overlayDb` and passes that variable to `RAISERROR`. `RETURN` stops the file when the current database is not `ReMicsDev`. Views, procedures, functions, and triggers are created with `EXEC` so `CREATE` can follow that check.

Company working tables that exist only on development (`venn`, `hulme`, `frse`, and the rest) are not scripted. The clone brings the other tables in those schemas, except the TS and ES file tables named above. The overlay uses the same file-table exclusion in every schema: `ft_*`, `fe_*`, `tp_*`, `tt_*`, and `te_*`, including triggers on those tables. SDF tables (`su_*`) are still compared when their schema is in the allow-list. The overlay adds allow-list tables (`web`, `adm`, `acct`, `releases`, `tabledef`, `versioninfo`), changed columns and indexes on those tables, and views, procedures, functions, and triggers in those schemas and in `dbo` that differ from `micsprod`. Modules in company schemas such as `hulme`, `frse`, and `venn` are left as the clone copied them. Their development copies reference file tables and types that are not copied.

Queue rows are not copied. These tables are seeded when they have 500 rows or fewer: `adm.fees`, `adm.feerx1`, `adm.feerx2`, `adm.feetx1`, `adm.feetx2`, `adm.pcn_account_details`, `releases.modversions`.

A run on 2026-11-17 produced 4 schemas, 46 tables, 39 keys, 20 indexes, 197 modules, and 7 seed batches. Three modules need a look before apply: `dbo.user_schema` (names `CLOUDMICSDEV`), `dbo.build_mail_attachments` (`STRING_SPLIT`, which SQL Server 2014 does not have), and `dbo.usp_CalculateBillingEstimateAndActual` (names `micsprod`). Do not save the generated overlay in the repo. It contains fee and account rows.

## After both scripts

- Confirm queue tables are empty.
- Read the flagged procedures before enabling any `ReMicsDev` Agent job.
- Create `CLOUDMICSPROD\IISReMicsSer` login and grants later in the cutover window.

## 3. First Agent job

`03_UserTablesReconcileReMicsDev.sql` is the first job to put on `PRODSQL`. The job name is `ReMics User Tables Reconcile`. Every new production job that writes `ReMicsDev` uses that `ReMics` prefix. Jobs that write `micsprod` do not. It is one T-SQL step, nightly at 02:30, and it is created disabled. It was added on `PRODSQL` on 2026-11-19 and left disabled. After the website is pointed at `ReMicsDev`, step 8 of [prod-domain-move.md](../prod-domain-move.md) runs the dry-run grid, starts the job once, and checks for a `LIVE` row before `@EnableJob = 1`.

## 4. Next Agent job

`04_ReMicsEmailQueue.sql` creates `ReMics Email Queue`, disabled. The step is the development job `Email Queue Local`: one T-SQL step in `ReMicsDev`, reading `adm.t_EmailQueue_local`, every 2 minutes, profile `AlertMailProfile`. The first run does not send mail. It lists unsent rows and whether that profile exists. After the website is on `ReMicsDev`, step 9 of [prod-domain-move.md](../prod-domain-move.md) creates `AlertMailProfile` (account `SES_AGENT_ACCOUNT`, SMTP `email-smtp.ca-central-1.amazonaws.com:587`) and leaves `FCSA Mail Profile` alone. Then `@InsertTestRow = 1` queues one message to `jscott@fcsa.ca`, and `@StartJob = 1` sends that row once. The script refuses to start when any other unsent row is present. `@EnableJob = 1` is the 2-minute schedule, and it stays off until that one message arrives. `Email Queue micsprod` is a separate job and is not this script.
