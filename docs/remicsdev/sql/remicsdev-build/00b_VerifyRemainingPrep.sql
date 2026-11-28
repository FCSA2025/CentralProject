/*
================================================================================
Remaining domain-move prep checks (T-SQL only) — PRODSQL
================================================================================
Run in SSMS against: WIN-P1HBPCLS6V4\PRODSQL
Read-only. Complements 00_VerifyReMicsDevPrep.sql after item 1 schema is done.

What this can check:
  - Eight-procedure review flags (detail + definition snippets)
  - Broader 2014 / path hazards in ReMicsDev modules
  - Missing RelInbox jobs (ReMics ProcessESFileSQL / ReMics ProcessTSFile)
  - ESLoad / ReMics job step UNC snippets
  - AlertMailProfile vs FCSA Mail Profile
  - CLOUDMICSPROD\IISReMicsSer login + ReMicsDev user/grants
  - Queue table emptiness
  - Rough ReMicsDev vs micsprod object-count compare

What this cannot check (leave for host/docs work):
  - Item 11 local admin / password-store / snapshot
  - web.config / DSN / IIS pool identity
  - GPO / domain join
  - \\IIS-REMICS-PROD\Updates ACL and .104 RelInbox folders on disk
  - Windows task Remicsdev Update Queue Local
================================================================================
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;

DECLARE @WantedDb sysname = N'ReMicsDev';
DECLARE @SourceDb sysname = N'micsprod';
DECLARE @sql nvarchar(max);
DECLARE @msg nvarchar(400);

IF DB_ID(@WantedDb) IS NULL
BEGIN
    RAISERROR('ReMicsDev is missing. Run 00_VerifyReMicsDevPrep.sql / clone first.', 16, 1);
    RETURN;
END

SET @msg = N'Remaining prep verify on ' + @@SERVERNAME + N' / ' + @WantedDb;
RAISERROR('%s', 0, 1, @msg) WITH NOWAIT;

/* -------------------------------------------------------------------------- */
RAISERROR('=== A. Checklist of remaining SQL-visible items ===', 0, 1) WITH NOWAIT;

SELECT
    item_id,
    item,
    status,
    detail
FROM (
    SELECT 1 AS sort_key, N'3' AS item_id, N'Eight-procedure review' AS item,
           N'OPEN' AS status,
           N'All eight present; mark Fine/Edit/xp_cmdshell from section B' AS detail
    UNION ALL
    SELECT 2, N'4a', N'ReMics ProcessESFileSQL job',
           CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessESFileSQL')
                THEN N'PRESENT' ELSE N'MISSING' END,
           N'Disabled RelInbox job writing ReMicsDev'
    UNION ALL
    SELECT 3, N'4b', N'ReMics ProcessTSFile job',
           CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessTSFile')
                THEN N'PRESENT' ELSE N'MISSING' END,
           N'Required: disabled RelInbox TS → ReMicsDev (not ProcessTSFileSQL on REMICS_DEV after cutover)'
    UNION ALL
    SELECT 4, N'4c', N'ReMics User Tables Reconcile',
           CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics User Tables Reconcile' AND enabled = 0)
                THEN N'OK_DISABLED'
                WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics User Tables Reconcile' AND enabled = 1)
                THEN N'ENABLED_TOO_EARLY'
                WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics User Tables Reconcile')
                THEN N'PRESENT'
                ELSE N'MISSING' END,
           N'Enable only after step 8'
    UNION ALL
    SELECT 5, N'4d', N'ReMics Email Queue',
           CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics Email Queue' AND enabled = 0)
                THEN N'OK_DISABLED'
                WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics Email Queue' AND enabled = 1)
                THEN N'ENABLED_TOO_EARLY'
                WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics Email Queue')
                THEN N'PRESENT'
                ELSE N'MISSING' END,
           N'Enable only after step 9 test'
    UNION ALL
    SELECT 6, N'4e', N'ESLoad Production AllInOne RelInbox path',
           CASE WHEN EXISTS (
                    SELECT 1
                    FROM msdb.dbo.sysjobs j
                    JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
                    WHERE j.name = N'ESLoad - Production - AllInOne'
                      AND s.command LIKE N'%\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox%'
                ) THEN N'OK_NAMED_SHARE'
                WHEN EXISTS (
                    SELECT 1
                    FROM msdb.dbo.sysjobs j
                    JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
                    WHERE j.name = N'ESLoad - Production - AllInOne'
                      AND s.command LIKE N'%UnprocessedESFiles%'
                ) THEN N'STILL_UnprocessedESFiles'
                WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ESLoad - Production - AllInOne')
                THEN N'PRESENT_PATH_UNKNOWN'
                ELSE N'MISSING' END,
           N'Prod classic ES should use RelInbox, not primary\UnprocessedESFiles'
    UNION ALL
    SELECT 7, N'9', N'AlertMailProfile',
           CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name = N'AlertMailProfile')
                THEN N'PRESENT' ELSE N'MISSING_step_9' END,
           N'Create after website on ReMicsDev; leave FCSA Mail Profile alone'
    UNION ALL
    SELECT 8, N'cutover', N'CLOUDMICSPROD\IISReMicsSer login',
           CASE WHEN EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'CLOUDMICSPROD\IISReMicsSer')
                THEN N'PRESENT' ELSE N'MISSING_cutover' END,
           N'Create login + ReMicsDev user/grants in stopped window'
    UNION ALL
    SELECT 9, N'queues', N'ReMicsDev queue tables empty',
           N'See section E',
           N'Must stay empty until cutover; do not copy live queue rows'
) AS x
ORDER BY sort_key;

/* -------------------------------------------------------------------------- */
RAISERROR('=== B. Eight procedures — Fine / Edit / xp_cmdshell sheet ===', 0, 1) WITH NOWAIT;

SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
;WITH want AS (
    SELECT * FROM (VALUES
        (N''dbo'', N''user_schema''),
        (N''dbo'', N''usp_ESSelect''),
        (N''dbo'', N''usp_TSSelect''),
        (N''dbo'', N''usp_CalculateBillingEstimateAndActual''),
        (N''releases'', N''AssignReleaseType''),
        (N''hulme'', N''IOgetFileSizeBytes''),
        (N''hulme'', N''IOgetFileSizeBytesAsString''),
        (N''hulme'', N''IOlistFilesinDirAsTable'')
    ) AS v(sch, obj)
),
resolved AS (
    SELECT w.sch, w.obj, o.object_id, o.type_desc,
           CONVERT(nvarchar(max), m.definition) AS defn
    FROM want AS w
    LEFT JOIN sys.schemas AS s ON s.name = w.sch
    LEFT JOIN sys.objects AS o ON o.schema_id = s.schema_id AND o.name = w.obj
    LEFT JOIN sys.sql_modules AS m ON m.object_id = o.object_id
)
SELECT
    r.sch,
    r.obj,
    CASE WHEN r.object_id IS NULL THEN N''MISSING'' ELSE N''PRESENT'' END AS status,
    r.type_desc,
    CASE
        WHEN r.object_id IS NULL THEN N''MISSING''
        WHEN LOWER(r.defn) LIKE N''%micsprod%'' THEN N''EDIT_names_micsprod''
        WHEN LOWER(r.defn) LIKE N''%cloudmicsdev%'' THEN N''EDIT_names_CLOUDMICSDEV''
        WHEN LOWER(r.defn) LIKE N''%string_split%''
          OR LOWER(r.defn) LIKE N''%string_agg%''
          OR LOWER(r.defn) LIKE N''%concat_ws%''
          OR LOWER(r.defn) LIKE N''%openjson%''
          OR LOWER(r.defn) LIKE N''%create or alter%'' THEN N''EDIT_2014_syntax''
        WHEN LOWER(r.defn) LIKE N''%xp_cmdshell%'' THEN N''xp_cmdshell_review_paths''
        ELSE N''Fine''
    END AS suggested_mark,
    CASE WHEN LOWER(ISNULL(r.defn, N'''')) LIKE N''%micsprod%'' THEN 1 ELSE 0 END AS has_micsprod,
    CASE WHEN LOWER(ISNULL(r.defn, N'''')) LIKE N''%cloudmicsdev%'' THEN 1 ELSE 0 END AS has_cloudmicsdev,
    CASE WHEN LOWER(ISNULL(r.defn, N'''')) LIKE N''%xp_cmdshell%'' THEN 1 ELSE 0 END AS has_xp_cmdshell,
    /* short excerpt around first interesting hit */
    CASE
        WHEN r.defn IS NULL THEN NULL
        WHEN CHARINDEX(N''micsprod'', LOWER(r.defn)) > 0
            THEN SUBSTRING(r.defn, CASE WHEN CHARINDEX(N''micsprod'', LOWER(r.defn)) > 40
                 THEN CHARINDEX(N''micsprod'', LOWER(r.defn)) - 40 ELSE 1 END, 120)
        WHEN CHARINDEX(N''cloudmicsdev'', LOWER(r.defn)) > 0
            THEN SUBSTRING(r.defn, CASE WHEN CHARINDEX(N''cloudmicsdev'', LOWER(r.defn)) > 40
                 THEN CHARINDEX(N''cloudmicsdev'', LOWER(r.defn)) - 40 ELSE 1 END, 120)
        WHEN CHARINDEX(N''xp_cmdshell'', LOWER(r.defn)) > 0
            THEN SUBSTRING(r.defn, CASE WHEN CHARINDEX(N''xp_cmdshell'', LOWER(r.defn)) > 40
                 THEN CHARINDEX(N''xp_cmdshell'', LOWER(r.defn)) - 40 ELSE 1 END, 120)
        ELSE LEFT(r.defn, 120)
    END AS excerpt120
FROM resolved AS r
ORDER BY r.sch, r.obj;
';
EXEC (@sql);

/* -------------------------------------------------------------------------- */
RAISERROR('=== C. Broader ReMicsDev module hazards (top 80) ===', 0, 1) WITH NOWAIT;

SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
SELECT TOP 80
    OBJECT_SCHEMA_NAME(m.object_id) AS sch,
    OBJECT_NAME(m.object_id) AS obj,
    o.type_desc,
    CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_split%'' THEN N''STRING_SPLIT;'' ELSE N'''' END
      + CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_agg%'' THEN N''STRING_AGG;'' ELSE N'''' END
      + CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%concat_ws%'' THEN N''CONCAT_WS;'' ELSE N'''' END
      + CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%openjson%'' THEN N''OPENJSON;'' ELSE N'''' END
      + CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%create or alter%'' THEN N''CREATE_OR_ALTER;'' ELSE N'''' END
      + CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%cloudmicsdev%'' THEN N''CLOUDMICSDEV;'' ELSE N'''' END
      + CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%micsprod%'' THEN N''micsprod;'' ELSE N'''' END
      AS hazards
FROM sys.sql_modules AS m
JOIN sys.objects AS o ON o.object_id = m.object_id
WHERE LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_split%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_agg%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%concat_ws%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%openjson%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%create or alter%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%cloudmicsdev%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%micsprod%''
ORDER BY hazards DESC, sch, obj;
';
EXEC (@sql);

/* -------------------------------------------------------------------------- */
RAISERROR('=== D. Job inventory + UNC excerpts ===', 0, 1) WITH NOWAIT;

SELECT
    j.name AS job_name,
    j.enabled,
    CASE WHEN j.name IN (
            N'ReMics ProcessESFileSQL',
            N'ReMics ProcessTSFile',
            N'ReMics User Tables Reconcile',
            N'ReMics Email Queue',
            N'ESLoad - Production - AllInOne'
         ) THEN N'tracked_prep'
         WHEN j.name LIKE N'ReMics %' THEN N'ReMics_other'
         ELSE N'related' END AS bucket
FROM msdb.dbo.sysjobs AS j
WHERE j.name LIKE N'ReMics %'
   OR j.name IN (N'ESLoad - Production - AllInOne', N'ProcessTSFile', N'ProcessESFileSQL')
   OR j.name LIKE N'%ProcessES%'
   OR j.name LIKE N'%ESLoad%'
ORDER BY bucket, j.name;

SELECT
    j.name AS job_name,
    s.step_id,
    s.database_name,
    CASE
        WHEN s.command LIKE N'%\\IIS-REMICS-PROD\Updates\%RelInbox%' THEN N'named_share_RelInbox'
        WHEN s.command LIKE N'%UnprocessedESFiles%' THEN N'UnprocessedESFiles'
        WHEN s.command LIKE N'%\\10.0.0.104\%' THEN N'unc_104'
        WHEN s.command LIKE N'%\\10.0.0.39\%' THEN N'unc_39'
        ELSE N'other_or_none'
    END AS path_kind,
    /* first UNC-ish window for eyeballing */
    CASE
        WHEN CHARINDEX(N'\\', s.command) > 0
            THEN REPLACE(REPLACE(SUBSTRING(s.command, CHARINDEX(N'\\', s.command), 90), CHAR(13), N' '), CHAR(10), N' ')
        ELSE NULL
    END AS unc_excerpt90
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobsteps AS s ON s.job_id = j.job_id
WHERE j.name LIKE N'ReMics %'
   OR j.name = N'ESLoad - Production - AllInOne'
   OR j.name LIKE N'%ESLoad%AllInOne%'
ORDER BY j.name, s.step_id;

SELECT
    N'ReMics ProcessESFileSQL' AS expected_job,
    CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessESFileSQL')
         THEN N'EXISTS' ELSE N'STILL_NEED_TO_CREATE_DISABLED' END AS status
UNION ALL
SELECT N'ReMics ProcessTSFile',
    CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessTSFile')
         THEN N'EXISTS' ELSE N'STILL_NEED_TO_CREATE_DISABLED_OR_LEAVE_ON_REMICS_DEV' END;

/* -------------------------------------------------------------------------- */
RAISERROR('=== E. Queue emptiness on ReMicsDev ===', 0, 1) WITH NOWAIT;

SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
SELECT q.table_name,
       CASE WHEN OBJECT_ID(q.table_name, N''U'') IS NULL THEN N''MISSING''
            ELSE N''PRESENT'' END AS present,
       CASE WHEN OBJECT_ID(q.table_name, N''U'') IS NULL THEN NULL
            ELSE CAST(NULL AS int) END AS row_count_placeholder
FROM (VALUES
    (N''adm.t_EmailQueue_local''),
    (N''adm.t_EmailQueue''),
    (N''adm.t_UpdateQueue_local''),
    (N''adm.t_InboxProcessing_local'')
) AS q(table_name);
';
EXEC (@sql);

/* Counts via dynamic SQL so missing tables do not fail compile. */
IF OBJECT_ID('tempdb..#q') IS NOT NULL DROP TABLE #q;
CREATE TABLE #q (table_name sysname NOT NULL, row_count int NULL, note nvarchar(100) NULL);

DECLARE @t sysname, @c int, @qsql nvarchar(400);
DECLARE qc CURSOR LOCAL FAST_FORWARD FOR
    SELECT table_name FROM (VALUES
        (N'adm.t_EmailQueue_local'),
        (N'adm.t_EmailQueue'),
        (N'adm.t_UpdateQueue_local'),
        (N'adm.t_InboxProcessing_local')
    ) AS v(table_name);
OPEN qc;
FETCH NEXT FROM qc INTO @t;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF OBJECT_ID(@WantedDb + N'.' + @t, N'U') IS NULL
        INSERT INTO #q (table_name, row_count, note) VALUES (@t, NULL, N'MISSING');
    ELSE
    BEGIN
        SET @qsql = N'SELECT @c = COUNT_BIG(*) FROM ' + QUOTENAME(@WantedDb) + N'.' + @t;
        BEGIN TRY
            EXEC sp_executesql @qsql, N'@c int OUTPUT', @c = @c OUTPUT;
            INSERT INTO #q (table_name, row_count, note)
            VALUES (@t, @c, CASE WHEN @c = 0 THEN N'OK_EMPTY' ELSE N'HAS_ROWS_DO_NOT_ENABLE_YET' END);
        END TRY
        BEGIN CATCH
            INSERT INTO #q (table_name, row_count, note)
            VALUES (@t, NULL, N'COUNT_FAILED');
        END CATCH
    END
    FETCH NEXT FROM qc INTO @t;
END
CLOSE qc;
DEALLOCATE qc;

SELECT table_name, row_count, note FROM #q ORDER BY table_name;

/* -------------------------------------------------------------------------- */
RAISERROR('=== F. Pool login / ReMicsDev user ===', 0, 1) WITH NOWAIT;

SELECT
    sp.name AS login_name,
    sp.type_desc,
    sp.is_disabled,
    CASE WHEN sp.name = N'CLOUDMICSPROD\IISReMicsSer' THEN N'needed_for_cutover'
         WHEN sp.name = N'CLOUDMICSDEV\IISReMicsSer' THEN N'dev_only_will_break_after_join'
         ELSE N'' END AS note
FROM sys.server_principals AS sp
WHERE sp.name LIKE N'%IISReMicsSer%'
   OR sp.name LIKE N'CLOUDMICSPROD\SQL%'
ORDER BY sp.name;

SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
SELECT dp.name AS db_principal, dp.type_desc, sp.name AS mapped_login,
       CASE WHEN dp.name LIKE N''%IISReMicsSer%'' THEN N''pool_user'' ELSE N'''' END AS note
FROM sys.database_principals AS dp
LEFT JOIN sys.server_principals AS sp ON sp.sid = dp.sid
WHERE dp.name LIKE N''%IISReMicsSer%''
   OR dp.name LIKE N''%SQLService%''
   OR dp.name LIKE N''%SQLAgentService%''
ORDER BY dp.name;
';
EXEC (@sql);

SELECT
    CASE WHEN EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'CLOUDMICSPROD\IISReMicsSer')
         THEN N'LOGIN_OK' ELSE N'STILL_NEED_LOGIN_IN_CUTOVER' END AS cloudmicsprod_pool_login;

/* -------------------------------------------------------------------------- */
RAISERROR('=== G. Rough object-count compare ReMicsDev vs micsprod ===', 0, 1) WITH NOWAIT;

IF DB_ID(@SourceDb) IS NULL
    SELECT N'micsprod missing on this instance' AS compare_status;
ELSE
BEGIN
    SET @sql = N'
SELECT
    N''' + REPLACE(@WantedDb, '''', '''''') + N''' AS db_name,
    (SELECT COUNT(*) FROM ' + QUOTENAME(@WantedDb) + N'.sys.tables) AS tables,
    (SELECT COUNT(*) FROM ' + QUOTENAME(@WantedDb) + N'.sys.procedures) AS procedures,
    (SELECT COUNT(*) FROM ' + QUOTENAME(@WantedDb) + N'.sys.views) AS views,
    (SELECT COUNT(*) FROM ' + QUOTENAME(@WantedDb) + N'.sys.objects WHERE type IN (N''FN'',N''IF'',N''TF'')) AS functions
UNION ALL
SELECT
    N''' + REPLACE(@SourceDb, '''', '''''') + N''',
    (SELECT COUNT(*) FROM ' + QUOTENAME(@SourceDb) + N'.sys.tables),
    (SELECT COUNT(*) FROM ' + QUOTENAME(@SourceDb) + N'.sys.procedures),
    (SELECT COUNT(*) FROM ' + QUOTENAME(@SourceDb) + N'.sys.views),
    (SELECT COUNT(*) FROM ' + QUOTENAME(@SourceDb) + N'.sys.objects WHERE type IN (N''FN'',N''IF'',N''TF''));
';
    EXEC (@sql);
    RAISERROR('Counts will not match (file tables excluded from clone; overlay adds website objects). Difference list is expected.', 0, 1) WITH NOWAIT;
END;

/* -------------------------------------------------------------------------- */
RAISERROR('=== H. Mail profiles ===', 0, 1) WITH NOWAIT;

SELECT name AS mail_profile FROM msdb.dbo.sysmail_profile ORDER BY name;

SELECT
    CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name = N'AlertMailProfile')
         THEN N'PRESENT' ELSE N'MISSING_create_in_step_9' END AS alert_mail_profile,
    CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name = N'FCSA Mail Profile')
         THEN N'PRESENT_leave_alone' ELSE N'MISSING' END AS fcsa_mail_profile;

RAISERROR('=== Done. Not covered by T-SQL: item 11, web.config/DSN/pool identity, GPO, Updates share ACL, .104 RelInbox folders, Update Queue Windows task. ===', 0, 1) WITH NOWAIT;
GO
