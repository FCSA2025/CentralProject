/*
================================================================================
Read-only prep check for ReMicsDev on PRODSQL (domain-move item 1 + related).
================================================================================
Run in SSMS against: WIN-P1HBPCLS6V4\PRODSQL
Any database context is fine; this script uses three-part names.

Does not change data. Safe to re-run.

Maps roughly to pre-join prep items:
  1  ReMicsDev clone / overlay status
  2  Collation + rough 2014 hazard scan on key modules
  3  Eight-procedure presence (review sheet input)
  4  ReMics* Agent jobs + mail profiles
  10 GPO is on the DC (not checked here); SQL login for pool is cutover work
  11 Local admin / password-store / snapshot (not SQL; leave incomplete)

Item 7 (other IIS sites on server 39): closed — remicsdev only matters.
================================================================================
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;

DECLARE @WantedDb sysname = N'ReMicsDev';
DECLARE @SourceDb sysname = N'micsprod';
DECLARE @sql nvarchar(max);
DECLARE @marker sysname;
DECLARE @cnt int;
DECLARE @cntSql nvarchar(400);

RAISERROR('=== 0. Instance ===', 0, 1) WITH NOWAIT;
SELECT
    @@SERVERNAME AS server_name,
    @@SERVICENAME AS instance_name,
    SERVERPROPERTY('ProductVersion') AS product_version,
    SERVERPROPERTY('ProductLevel') AS product_level,
    SERVERPROPERTY('Edition') AS edition,
    CONVERT(varchar(128), SERVERPROPERTY('Collation')) AS instance_collation;

SELECT servicename, service_account, status_desc
FROM sys.dm_server_services
ORDER BY servicename;

SELECT name AS config_name, value_in_use
FROM sys.configurations
WHERE name IN (N'xp_cmdshell', N'show advanced options', N'clr enabled')
ORDER BY name;

RAISERROR('=== 1. Database presence / size / collation (item 1) ===', 0, 1) WITH NOWAIT;
IF DB_ID(@WantedDb) IS NULL
BEGIN
    SELECT
        N'MISSING' AS remicsdev_status,
        N'ReMicsDev does not exist on this instance.' AS detail;
END
ELSE
BEGIN
    SELECT
        d.name,
        d.database_id,
        d.state_desc,
        d.recovery_model_desc,
        d.compatibility_level,
        d.collation_name,
        CASE WHEN d.collation_name = CONVERT(sysname, SERVERPROPERTY('Collation'))
             THEN N'MATCH_INSTANCE' ELSE N'DIFFER_FROM_INSTANCE' END AS vs_instance_collation,
        CASE
            WHEN DB_ID(@SourceDb) IS NULL THEN N'micsprod_MISSING'
            WHEN d.collation_name = CONVERT(sysname, DATABASEPROPERTYEX(@SourceDb, 'Collation'))
                 THEN N'MATCH_micsprod'
            ELSE N'DIFFER_FROM_micsprod'
        END AS vs_micsprod_collation,
        CAST(SUM(mf.size) * 8.0 / 1024 AS decimal(18, 1)) AS size_mb
    FROM sys.databases AS d
    JOIN sys.master_files AS mf ON mf.database_id = d.database_id
    WHERE d.name = @WantedDb
    GROUP BY d.name, d.database_id, d.state_desc, d.recovery_model_desc,
             d.compatibility_level, d.collation_name;

    IF DB_ID(@SourceDb) IS NOT NULL
    BEGIN
        SELECT
            @SourceDb AS name,
            CONVERT(sysname, DATABASEPROPERTYEX(@SourceDb, 'Collation')) AS collation_name,
            CAST(SUM(mf.size) * 8.0 / 1024 AS decimal(18, 1)) AS size_mb
        FROM sys.master_files AS mf
        WHERE mf.database_id = DB_ID(@SourceDb);
    END
END;

RAISERROR('=== 1b. Object counts (empty vs clone vs overlay) ===', 0, 1) WITH NOWAIT;
IF DB_ID(@WantedDb) IS NULL
BEGIN
    SELECT N'skip' AS object_counts, N'ReMicsDev missing' AS detail;
END
ELSE
BEGIN
    SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
SELECT
    (SELECT COUNT(*) FROM sys.schemas WHERE schema_id > 4 OR name IN (N''dbo'',N''web'',N''adm'',N''acct'',N''releases'',N''tabledef'',N''versioninfo'',N''main'',N''hulme'',N''venn'',N''frse'')) AS schema_rows_interesting,
    (SELECT COUNT(*) FROM sys.tables) AS user_tables,
    (SELECT COUNT(*) FROM sys.tables AS t JOIN sys.schemas AS s ON s.schema_id = t.schema_id
      WHERE t.name LIKE N''ft[_]%'' OR t.name LIKE N''fe[_]%'' OR t.name LIKE N''tp[_]%''
         OR t.name LIKE N''tt[_]%'' OR t.name LIKE N''te[_]%'') AS ts_es_file_tables_should_be_0_after_clone,
    (SELECT COUNT(*) FROM sys.procedures) AS procedures,
    (SELECT COUNT(*) FROM sys.objects WHERE type IN (N''FN'',N''IF'',N''TF'')) AS functions,
    (SELECT COUNT(*) FROM sys.views) AS views,
    (SELECT COUNT(*) FROM sys.synonyms) AS synonyms,
    CASE
        WHEN NOT EXISTS (SELECT 1 FROM sys.tables) THEN N''EMPTY_NO_USER_TABLES''
        WHEN OBJECT_ID(N''web.user_tables'', N''U'') IS NOT NULL
         AND OBJECT_ID(N''adm.t_EmailQueue_local'', N''U'') IS NOT NULL
         AND OBJECT_ID(N''web.ReconcileUserTables'', N''P'') IS NOT NULL
            THEN N''LIKELY_CLONE_PLUS_OVERLAY''
        WHEN OBJECT_ID(N''web.user_tables'', N''U'') IS NOT NULL
            THEN N''LIKELY_CLONE_PARTIAL_OR_NO_OVERLAY''
        ELSE N''HAS_TABLES_UNKNOWN_SHAPE''
    END AS inferred_status;
';
    EXEC (@sql);

    IF OBJECT_ID('tempdb..#markers') IS NOT NULL DROP TABLE #markers;
    CREATE TABLE #markers (
        marker sysname NOT NULL,
        obj_type char(2) NOT NULL, /* U or P */
        present bit NOT NULL,
        extra nvarchar(100) NULL
    );

    /* Stay in caller's DB; resolve objects with three-part / DB_ID-safe OBJECT_ID. */
    INSERT INTO #markers (marker, obj_type, present, extra)
    SELECT v.marker, v.obj_type,
           CASE WHEN OBJECT_ID(@WantedDb + N'.' + v.obj_name, v.obj_type) IS NULL THEN 0 ELSE 1 END,
           NULL
    FROM (VALUES
        (N'web.user_tables', N'U', N'web.user_tables'),
        (N'adm.t_EmailQueue_local', N'U', N'adm.t_EmailQueue_local'),
        (N'adm.t_UpdateQueue_local', N'U', N'adm.t_UpdateQueue_local'),
        (N'adm.t_InboxProcessing_local', N'U', N'adm.t_InboxProcessing_local'),
        (N'adm.t_EmailQueue', N'U', N'adm.t_EmailQueue'),
        (N'web.ReconcileUserTables', N'P', N'web.ReconcileUserTables'),
        (N'dbo.usp_ESSelect', N'P', N'dbo.usp_ESSelect'),
        (N'dbo.usp_TSSelect', N'P', N'dbo.usp_TSSelect')
    ) AS v(marker, obj_type, obj_name);

    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT marker FROM #markers WHERE obj_type = 'U' AND present = 1;
    OPEN c;
    FETCH NEXT FROM c INTO @marker;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @cntSql = N'SELECT @c = COUNT(*) FROM ' + QUOTENAME(@WantedDb) + N'.' + @marker + N';';
        BEGIN TRY
            EXEC sp_executesql @cntSql, N'@c int OUTPUT', @c = @cnt OUTPUT;
            UPDATE #markers SET extra = N'rows=' + CONVERT(nvarchar(20), @cnt) WHERE marker = @marker;
        END TRY
        BEGIN CATCH
            UPDATE #markers SET extra = N'count_failed:' + CONVERT(nvarchar(20), ERROR_NUMBER())
            WHERE marker = @marker;
        END CATCH
        FETCH NEXT FROM c INTO @marker;
    END
    CLOSE c;
    DEALLOCATE c;

    SELECT marker, present, extra FROM #markers ORDER BY marker;
END;

RAISERROR('=== 2/3. Eight procedures + hazard text scan (items 2 and 3) ===', 0, 1) WITH NOWAIT;
IF DB_ID(@WantedDb) IS NULL
BEGIN
    SELECT N'skip' AS eight_proc_review, N'ReMicsDev missing' AS detail;
END
ELSE
BEGIN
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
    SELECT
        w.sch,
        w.obj,
        o.object_id,
        o.type_desc,
        CASE WHEN o.object_id IS NULL THEN N''MISSING'' ELSE N''PRESENT'' END AS status
    FROM want AS w
    LEFT JOIN sys.schemas AS s ON s.name = w.sch
    LEFT JOIN sys.objects AS o ON o.schema_id = s.schema_id AND o.name = w.obj
)
SELECT
    r.sch,
    r.obj,
    r.status,
    r.type_desc,
    CASE WHEN r.object_id IS NULL THEN NULL
         WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%micsprod%'' THEN 1 ELSE 0 END AS text_has_micsprod,
    CASE WHEN r.object_id IS NULL THEN NULL
         WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%cloudmicsdev%'' THEN 1 ELSE 0 END AS text_has_cloudmicsdev,
    CASE WHEN r.object_id IS NULL THEN NULL
         WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_split%'' THEN 1 ELSE 0 END AS text_has_string_split,
    CASE WHEN r.object_id IS NULL THEN NULL
         WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_agg%'' THEN 1 ELSE 0 END AS text_has_string_agg,
    CASE WHEN r.object_id IS NULL THEN NULL
         WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%create or alter%'' THEN 1 ELSE 0 END AS text_has_create_or_alter,
    CASE WHEN r.object_id IS NULL THEN NULL
         WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%xp_cmdshell%'' THEN 1 ELSE 0 END AS text_has_xp_cmdshell
FROM resolved AS r
LEFT JOIN sys.sql_modules AS m ON m.object_id = r.object_id
ORDER BY r.sch, r.obj;
';
    EXEC (@sql);

    /* Broader 2014 hazard scan on all modules (item 2 input). */
    SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
SELECT TOP 50
    OBJECT_SCHEMA_NAME(m.object_id) AS sch,
    OBJECT_NAME(m.object_id) AS obj,
    CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_split%'' THEN N''STRING_SPLIT'' END AS h1,
    CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_agg%'' THEN N''STRING_AGG'' END AS h2,
    CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%concat_ws%'' THEN N''CONCAT_WS'' END AS h3,
    CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%openjson%'' THEN N''OPENJSON'' END AS h4,
    CASE WHEN LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%create or alter%'' THEN N''CREATE_OR_ALTER'' END AS h5
FROM sys.sql_modules AS m
WHERE LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_split%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%string_agg%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%concat_ws%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%openjson%''
   OR LOWER(CONVERT(nvarchar(max), m.definition)) LIKE N''%create or alter%''
ORDER BY sch, obj;
';
    EXEC (@sql);
END;

RAISERROR('=== 4. Agent jobs + Database Mail (item 4) ===', 0, 1) WITH NOWAIT;
SELECT
    j.name AS job_name,
    j.enabled,
    j.date_created,
    j.date_modified,
    CASE
        WHEN j.name = N'ReMics User Tables Reconcile' THEN N'expected_disabled_until_step_8'
        WHEN j.name LIKE N'ReMics %' THEN N'ReMicsDev_writer'
        WHEN j.name LIKE N'%ES%' OR j.name LIKE N'%TS%' OR j.name LIKE N'%Email%' THEN N'review'
        ELSE N'other'
    END AS note
FROM msdb.dbo.sysjobs AS j
WHERE j.name LIKE N'ReMics %'
   OR j.name LIKE N'%ProcessES%'
   OR j.name LIKE N'%ProcessTS%'
   OR j.name LIKE N'%Email Queue%'
   OR j.name LIKE N'%ESLoad%'
ORDER BY j.name;

SELECT
    j.name AS job_name,
    s.step_id,
    s.step_name,
    s.database_name,
    s.subsystem,
    CASE
        WHEN s.command LIKE N'%\\IIS-REMICS-PROD\Updates\%RelInbox%' THEN N'named_share_RelInbox'
        WHEN s.command LIKE N'%UnprocessedESFiles%' THEN N'mentions_UnprocessedESFiles'
        WHEN s.command LIKE N'%\\10.0.0.39\d$\%' THEN N'old_39_d$'
        WHEN s.command LIKE N'%\\10.0.0.104\%' THEN N'prod_web_104'
        ELSE N'no_inbox_unc_or_n_a'
    END AS path_kind
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobsteps AS s ON s.job_id = j.job_id
WHERE j.name LIKE N'ReMics %'
   OR j.name LIKE N'%ProcessES%'
   OR j.name LIKE N'%ESLoad%'
ORDER BY j.name, s.step_id;

SELECT p.name AS mail_profile
FROM msdb.dbo.sysmail_profile AS p
ORDER BY p.name;

SELECT
    CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name = N'AlertMailProfile')
         THEN N'PRESENT' ELSE N'MISSING_create_in_step_9' END AS alert_mail_profile,
    CASE WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name = N'FCSA Mail Profile')
         THEN N'PRESENT_leave_alone' ELSE N'MISSING' END AS fcsa_mail_profile;

RAISERROR('=== Pool login on this instance (cutover prerequisite; not item 11) ===', 0, 1) WITH NOWAIT;
SELECT
    sp.name AS login_name,
    sp.type_desc,
    sp.is_disabled,
    CASE WHEN sp.name IN (N'CLOUDMICSPROD\IISReMicsSer', N'CLOUDMICSDEV\IISReMicsSer')
         THEN N'pool_candidate' ELSE N'' END AS note
FROM sys.server_principals AS sp
WHERE sp.name LIKE N'%IISReMicsSer%'
   OR sp.name LIKE N'%SQLService%'
   OR sp.name LIKE N'%SQLAgentService%'
ORDER BY sp.name;

IF DB_ID(@WantedDb) IS NOT NULL
BEGIN
    SET @sql = N'
USE ' + QUOTENAME(@WantedDb) + N';
SELECT dp.name AS db_user, dp.type_desc, sp.name AS mapped_login
FROM sys.database_principals AS dp
LEFT JOIN sys.server_principals AS sp ON sp.sid = dp.sid
WHERE dp.name LIKE N''%IISReMicsSer%''
   OR dp.name LIKE N''%SQLService%''
   OR dp.name LIKE N''%SQLAgentService%''
ORDER BY dp.name;
';
    EXEC (@sql);
END;

RAISERROR('=== Disk (item 1 free-space context; not a stop gate) ===', 0, 1) WITH NOWAIT;
EXEC xp_fixeddrives;

RAISERROR('=== How to read item 1 ===', 0, 1) WITH NOWAIT;
RAISERROR('EMPTY_NO_USER_TABLES -> run 01_Clone then 02 overlay apply', 0, 1) WITH NOWAIT;
RAISERROR('LIKELY_CLONE_PARTIAL_OR_NO_OVERLAY -> clone present; apply overlay_*.sql', 0, 1) WITH NOWAIT;
RAISERROR('LIKELY_CLONE_PLUS_OVERLAY -> schema side of item 1 looks done; still refresh rows in cutover window', 0, 1) WITH NOWAIT;
RAISERROR('Queue tables should have 0 rows (or be missing until overlay).', 0, 1) WITH NOWAIT;
RAISERROR('Item 11 (local admin / password-store / snapshot) is incomplete and is not checked by this script.', 0, 1) WITH NOWAIT;
RAISERROR('Done. Result grids are on the Results tab (not Messages).', 0, 1) WITH NOWAIT;
GO

