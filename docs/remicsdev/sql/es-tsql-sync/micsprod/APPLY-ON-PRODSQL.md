# Apply ES T-SQL minor fixes + RelInbox job on production

**Do not run until RelInbox folders exist on `.104` and classic Transfer targets RelInbox.**

## 1. Folders on IIS / file host (`10.0.0.104`)

```text
D:\updates\ESFiles\RelInbox
D:\updates\ESFiles\RelInbox\RelCompleted
```

Optional: move any classic pending files from `D:\updates\primary\UnprocessedESFiles` into `RelInbox` (leave rewrite fixtures alone if that folder is still used by MeUpdate).

## 2. Procedures on `micsprod` (PRODSQL)

In SSMS run:

`docs/remicsdev/sql/es-tsql-sync/SSMS_01_micsprod_ES_procedure_fixes.sql`

(`usp_ESSelect` harden + `usp_ESImport` `[dbo]` fix; LK kept. Validate/Update/UpdateLK unchanged.)

## 3. Job

In SSMS run (idempotent — drops then recreates, avoids Msg 14261):

`docs/remicsdev/sql/es-tsql-sync/SSMS_02_micsprod_ESLoad_Production_AllInOne_job.sql`

Leave the job **disabled** until a single file is walked through RelInbox → RelCompleted.

## 4. Website / Transfer

Classic T-SQL ES drop path must become `...\ESFiles\RelInbox`. On remicsdev that Transfer cutover is done (Phase 3, 2026-11-27): `exportForUpdate` and `dbupdate.ashx` staging lookup use RelInbox; MeUpdate / Update Queue stay on `primary\UnprocessedESFiles`. Production `.104` still needs the same Transfer path change when its RelInbox job is enabled.
