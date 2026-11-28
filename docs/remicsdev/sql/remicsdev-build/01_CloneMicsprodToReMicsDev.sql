/*
  Clone micsprod into ReMicsDev on the production SQL Server.

  Where:  SSMS on WIN-P1HBPCLS6V4\PRODSQL (SQL Server 2014).
  Writes: ReMicsDev only. micsprod is read.
  First:  leave @Execute = 0 and run. Review the grids.
  Then:   set query timeout to 0 (Tools, Options, Query Execution),
          set @Execute = 1, and run again.

  Tables are created with SELECT * INTO, so triggers do not fire, timestamp
  values are regenerated, and filegroups on micsprod are not reused. Clustered
  keys are added afterwards. That rebuild needs tempdb space.

  Queue and logger tables are created empty. See #SkipData.

  TS and ES user-file tables are not copied. Those are the company-schema
  tables named ft_* (TS file), fe_* (ES file), tp_* (parm), tt_* and te_*
  (the latest run). web.user_tables rows for those files (tabletype 0, 5,
  417) are deleted after the copy. SDF tables (su_*) are still copied.

  A second run drops and reloads ReMicsDev user objects. It will not start
  unless @AllowNonEmpty = 1, and it will not start at all on the development
  instance (there RemicsDev is the live website database).
*/
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT OFF;
GO

DECLARE @SourceDb sysname = N'micsprod';
DECLARE @TargetDb sysname = N'ReMicsDev';
DECLARE @Execute bit = 0;
DECLARE @AllowNonEmpty bit = 0;
DECLARE @AcknowledgeWarnings bit = 0;
DECLARE @SetSimpleRecovery bit = 1;
DECLARE @MaxTables int = 0; -- 0 = all. Smoke test: 20, and modules are skipped.
DECLARE @ProdServer sysname = N'WIN-P1HBPCLS6V4\PRODSQL';

DECLARE @OriginalRecovery nvarchar(60);
DECLARE @sql nvarchar(max);
DECLARE @n int;
DECLARE @SkippedFileTables int = 0;

IF DB_ID(@SourceDb) IS NULL OR DB_ID(@TargetDb) IS NULL
BEGIN
    RAISERROR('Source or target database is not on this instance (%s).', 16, 1, @@SERVERNAME);
    RETURN;
END
IF @SourceDb = @TargetDb
   OR @TargetDb IN (N'micsprod', N'master', N'model', N'msdb', N'tempdb', N'ReMicsProd')
BEGIN
    RAISERROR('Refusing target database %s.', 16, 1, @TargetDb);
    RETURN;
END
IF @Execute = 1 AND @@SERVERNAME <> @ProdServer
BEGIN
    RAISERROR('Execute is allowed only on %s. This session is %s. Leave @Execute = 0 to preview.', 16, 1, @ProdServer, @@SERVERNAME);
    RETURN;
END

SELECT @OriginalRecovery = recovery_model_desc
FROM sys.databases
WHERE name = @TargetDb;

SELECT
    @@SERVERNAME AS server_name,
    d.name AS database_name,
    d.collation_name,
    d.recovery_model_desc,
    d.compatibility_level,
    d.state_desc,
    SUM(CASE WHEN mf.type = 0 THEN CONVERT(bigint, mf.size) ELSE 0 END) * 8 / 1024 AS data_file_mb,
    SUM(CASE WHEN mf.type = 1 THEN CONVERT(bigint, mf.size) ELSE 0 END) * 8 / 1024 AS log_file_mb
FROM sys.databases AS d
JOIN sys.master_files AS mf ON mf.database_id = d.database_id
WHERE d.name IN (@SourceDb, @TargetDb)
GROUP BY d.name, d.collation_name, d.recovery_model_desc, d.compatibility_level, d.state_desc
ORDER BY d.name;

IF OBJECT_ID('tempdb..#SkipData') IS NOT NULL DROP TABLE #SkipData;
CREATE TABLE #SkipData (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    PRIMARY KEY (sch, tbl)
);
INSERT INTO #SkipData (sch, tbl) VALUES
    (N'adm', N't_EmailQueue'),
    (N'adm', N't_EmailQueue_local'),
    (N'adm', N't_UpdateQueue_local'),
    (N'adm', N't_InboxProcessing_local'),
    (N'web', N'tsip_queue'),
    (N'web', N'tsip_queue_errors'),
    (N'web', N'dblogger'),
    (N'web', N'user_tables_reconcile_run'),
    (N'web', N'user_tables_reconcile_log'),
    (N'web', N'gate_f_regression_run'),
    (N'web', N'gate_f_regression_finding'),
    (N'web', N'gate_f_regression_log');

IF OBJECT_ID('tempdb..#Tables') IS NOT NULL DROP TABLE #Tables;
CREATE TABLE #Tables (
    object_id int NOT NULL PRIMARY KEY,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    skip_data bit NOT NULL
);

IF OBJECT_ID('tempdb..#Ix') IS NOT NULL DROP TABLE #Ix;
CREATE TABLE #Ix (
    object_id int NOT NULL,
    index_id int NOT NULL,
    index_name sysname NOT NULL,
    is_primary_key bit NOT NULL,
    is_unique_constraint bit NOT NULL,
    is_unique bit NOT NULL,
    index_type tinyint NOT NULL,
    is_disabled bit NOT NULL,
    filter_definition nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    fill_factor tinyint NOT NULL,
    is_padded bit NOT NULL,
    ignore_dup_key bit NOT NULL,
    allow_row_locks bit NOT NULL,
    allow_page_locks bit NOT NULL,
    compression_desc nvarchar(60) COLLATE Latin1_General_CI_AI NULL,
    key_ordinal int NOT NULL,
    is_included bit NOT NULL,
    is_descending bit NOT NULL,
    col_name sysname COLLATE Latin1_General_CI_AI NOT NULL
);

IF OBJECT_ID('tempdb..#Defaults') IS NOT NULL DROP TABLE #Defaults;
CREATE TABLE #Defaults (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    constraint_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    col_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    definition nvarchar(max) COLLATE Latin1_General_CI_AI NOT NULL
);

IF OBJECT_ID('tempdb..#Checks') IS NOT NULL DROP TABLE #Checks;
CREATE TABLE #Checks (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    constraint_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    definition nvarchar(max) COLLATE Latin1_General_CI_AI NOT NULL,
    is_disabled bit NOT NULL,
    is_not_trusted bit NOT NULL
);

IF OBJECT_ID('tempdb..#Fk') IS NOT NULL DROP TABLE #Fk;
CREATE TABLE #Fk (
    constraint_object_id int NOT NULL PRIMARY KEY,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    constraint_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    ref_sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    ref_tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    delete_action tinyint NOT NULL,
    update_action tinyint NOT NULL,
    is_disabled bit NOT NULL,
    is_not_trusted bit NOT NULL
);

IF OBJECT_ID('tempdb..#FkCol') IS NOT NULL DROP TABLE #FkCol;
CREATE TABLE #FkCol (
    constraint_object_id int NOT NULL,
    constraint_column_id int NOT NULL,
    parent_col sysname COLLATE Latin1_General_CI_AI NOT NULL,
    ref_col sysname COLLATE Latin1_General_CI_AI NOT NULL
);

IF OBJECT_ID('tempdb..#Modules') IS NOT NULL DROP TABLE #Modules;
CREATE TABLE #Modules (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    obj_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    obj_type char(2) NOT NULL,
    ansi_nulls bit NULL,
    quoted_id bit NULL,
    definition nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    warning_level nvarchar(10) COLLATE Latin1_General_CI_AI NULL,
    warning_text nvarchar(400) COLLATE Latin1_General_CI_AI NULL
);

IF OBJECT_ID('tempdb..#Syn') IS NOT NULL DROP TABLE #Syn;
CREATE TABLE #Syn (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    syn_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    base_object_name nvarchar(1035) COLLATE Latin1_General_CI_AI NOT NULL,
    warning_level nvarchar(10) COLLATE Latin1_General_CI_AI NULL,
    warning_text nvarchar(400) COLLATE Latin1_General_CI_AI NULL
);

SET @sql = N'
INSERT INTO #Tables (object_id, sch, tbl, skip_data)
SELECT t.object_id, s.name, t.name, CASE WHEN k.tbl IS NOT NULL THEN 1 ELSE 0 END
FROM ' + QUOTENAME(@SourceDb) + N'.sys.tables AS t
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
LEFT JOIN #SkipData AS k ON k.sch = s.name AND k.tbl = t.name
WHERE t.is_ms_shipped = 0
  AND s.name NOT IN (
      N''guest'', N''INFORMATION_SCHEMA'', N''sys'',
      N''db_owner'', N''db_accessadmin'', N''db_securityadmin'', N''db_ddladmin'',
      N''db_backupoperator'', N''db_datareader'', N''db_datawriter'',
      N''db_denydatareader'', N''db_denydatawriter'')
  AND t.name NOT LIKE N''ft[_]%''
  AND t.name NOT LIKE N''fe[_]%''
  AND t.name NOT LIKE N''tp[_]%''
  AND t.name NOT LIKE N''tt[_]%''
  AND t.name NOT LIKE N''te[_]%'' ;';
EXEC sys.sp_executesql @sql;

SET @sql = N'
SELECT @skipped = COUNT(*)
FROM ' + QUOTENAME(@SourceDb) + N'.sys.tables AS t
WHERE t.is_ms_shipped = 0
  AND (
      t.name LIKE N''ft[_]%'' OR t.name LIKE N''fe[_]%''
      OR t.name LIKE N''tp[_]%'' OR t.name LIKE N''tt[_]%''
      OR t.name LIKE N''te[_]%''
  );';
EXEC sys.sp_executesql @sql, N'@skipped int OUTPUT', @SkippedFileTables OUTPUT;

IF @MaxTables > 0
BEGIN
    ;WITH ranked AS (
        SELECT object_id, ROW_NUMBER() OVER (ORDER BY sch, tbl) AS rn
        FROM #Tables
    )
    DELETE t
    FROM #Tables AS t
    JOIN ranked AS r ON r.object_id = t.object_id
    WHERE r.rn > @MaxTables;
END

SET @sql = N'
INSERT INTO #Ix (
    object_id, index_id, index_name, is_primary_key, is_unique_constraint, is_unique,
    index_type, is_disabled, filter_definition, fill_factor, is_padded, ignore_dup_key,
    allow_row_locks, allow_page_locks, compression_desc,
    key_ordinal, is_included, is_descending, col_name)
SELECT
    i.object_id, i.index_id, i.name, i.is_primary_key, i.is_unique_constraint, i.is_unique,
    i.type, i.is_disabled, i.filter_definition, i.fill_factor, i.is_padded, i.ignore_dup_key,
    i.allow_row_locks, i.allow_page_locks, p.data_compression_desc,
    ic.key_ordinal, ic.is_included_column, ic.is_descending_key, c.name
FROM ' + QUOTENAME(@SourceDb) + N'.sys.indexes AS i
JOIN #Tables AS k ON k.object_id = i.object_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.index_columns AS ic
    ON ic.object_id = i.object_id AND ic.index_id = i.index_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.columns AS c
    ON c.object_id = ic.object_id AND c.column_id = ic.column_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.partitions AS p
    ON p.object_id = i.object_id AND p.index_id = i.index_id AND p.partition_number = 1
WHERE i.type IN (1, 2)
  AND i.is_hypothetical = 0
  AND i.name IS NOT NULL;';
EXEC sys.sp_executesql @sql;

SET @sql = N'
INSERT INTO #Defaults (sch, tbl, constraint_name, col_name, definition)
SELECT s.name, t.name, dc.name, c.name, dc.definition
FROM ' + QUOTENAME(@SourceDb) + N'.sys.default_constraints AS dc
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.tables AS t ON t.object_id = dc.parent_object_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.columns AS c
    ON c.object_id = dc.parent_object_id AND c.column_id = dc.parent_column_id
JOIN #Tables AS k ON k.object_id = t.object_id;';
EXEC sys.sp_executesql @sql;

SET @sql = N'
INSERT INTO #Checks (sch, tbl, constraint_name, definition, is_disabled, is_not_trusted)
SELECT s.name, t.name, cc.name, cc.definition, cc.is_disabled, cc.is_not_trusted
FROM ' + QUOTENAME(@SourceDb) + N'.sys.check_constraints AS cc
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.tables AS t ON t.object_id = cc.parent_object_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
JOIN #Tables AS k ON k.object_id = t.object_id;';
EXEC sys.sp_executesql @sql;

SET @sql = N'
INSERT INTO #Fk (
    constraint_object_id, sch, tbl, constraint_name, ref_sch, ref_tbl,
    delete_action, update_action, is_disabled, is_not_trusted)
SELECT
    fk.object_id, s.name, t.name, fk.name, rs.name, rt.name,
    fk.delete_referential_action, fk.update_referential_action, fk.is_disabled, fk.is_not_trusted
FROM ' + QUOTENAME(@SourceDb) + N'.sys.foreign_keys AS fk
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.tables AS t ON t.object_id = fk.parent_object_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.tables AS rt ON rt.object_id = fk.referenced_object_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS rs ON rs.schema_id = rt.schema_id
JOIN #Tables AS k ON k.object_id = t.object_id;

INSERT INTO #FkCol (constraint_object_id, constraint_column_id, parent_col, ref_col)
SELECT fkc.constraint_object_id, fkc.constraint_column_id, pc.name, rc.name
FROM ' + QUOTENAME(@SourceDb) + N'.sys.foreign_key_columns AS fkc
JOIN #Fk AS f ON f.constraint_object_id = fkc.constraint_object_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.columns AS pc
    ON pc.object_id = fkc.parent_object_id AND pc.column_id = fkc.parent_column_id
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.columns AS rc
    ON rc.object_id = fkc.referenced_object_id AND rc.column_id = fkc.referenced_column_id;';
EXEC sys.sp_executesql @sql;

IF @MaxTables = 0
BEGIN
    SET @sql = N'
    INSERT INTO #Modules (sch, obj_name, obj_type, ansi_nulls, quoted_id, definition)
    SELECT s.name, o.name, o.type, m.uses_ansi_nulls, m.uses_quoted_identifier, m.definition
    FROM ' + QUOTENAME(@SourceDb) + N'.sys.sql_modules AS m
    JOIN ' + QUOTENAME(@SourceDb) + N'.sys.objects AS o ON o.object_id = m.object_id
    JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS s ON s.schema_id = o.schema_id
    WHERE o.is_ms_shipped = 0
      AND o.type IN (''P'', ''V'', ''FN'', ''IF'', ''TF'', ''TR'');';
    EXEC sys.sp_executesql @sql;

    UPDATE #Modules
    SET warning_level = N'review',
        warning_text = LEFT(
            CASE WHEN definition LIKE N'%CLOUDMICSDEV%' THEN N'CLOUDMICSDEV ' ELSE N'' END
            + CASE WHEN definition LIKE N'%[[]micsprod]%' OR definition LIKE N'%micsprod.%' THEN N'micsprod ' ELSE N'' END
            + CASE WHEN definition LIKE N'%STRING_SPLIT%' OR definition LIKE N'%STRING_AGG%'
                     OR definition LIKE N'%OPENJSON%' OR definition LIKE N'%CONCAT_WS%'
                     OR definition LIKE N'%JSON_VALUE%' OR definition LIKE N'%AT TIME ZONE%'
                     OR definition LIKE N'%[^A-Za-z]TRIM(%'
                   THEN N'SQL2016+ syntax ' ELSE N'' END, 400)
    WHERE definition LIKE N'%CLOUDMICSDEV%'
       OR definition LIKE N'%[[]micsprod]%'
       OR definition LIKE N'%micsprod.%'
       OR definition LIKE N'%STRING_SPLIT%'
       OR definition LIKE N'%STRING_AGG%'
       OR definition LIKE N'%OPENJSON%'
       OR definition LIKE N'%CONCAT_WS%'
       OR definition LIKE N'%JSON_VALUE%'
       OR definition LIKE N'%AT TIME ZONE%'
       OR definition LIKE N'%[^A-Za-z]TRIM(%';

    UPDATE #Modules
    SET warning_level = N'skip',
        warning_text = N'Encrypted or missing definition'
    WHERE definition IS NULL;
END

SET @sql = N'
INSERT INTO #Syn (sch, syn_name, base_object_name)
SELECT s.name, y.name, y.base_object_name
FROM ' + QUOTENAME(@SourceDb) + N'.sys.synonyms AS y
JOIN ' + QUOTENAME(@SourceDb) + N'.sys.schemas AS s ON s.schema_id = y.schema_id;';
EXEC sys.sp_executesql @sql;

UPDATE #Syn
SET warning_level = N'review',
    warning_text = N'Synonym target mentions micsprod or CLOUDMICSDEV'
WHERE base_object_name LIKE N'%micsprod%'
   OR base_object_name LIKE N'%CLOUDMICSDEV%';

IF OBJECT_ID('tempdb..#Clone') IS NOT NULL DROP TABLE #Clone;
CREATE TABLE #Clone (
    seq int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    phase nvarchar(40) COLLATE Latin1_General_CI_AI NOT NULL,
    obj_name nvarchar(500) COLLATE Latin1_General_CI_AI NOT NULL,
    warning_level nvarchar(10) COLLATE Latin1_General_CI_AI NULL,
    warning_text nvarchar(400) COLLATE Latin1_General_CI_AI NULL,
    ansi_nulls bit NULL,
    quoted_id bit NULL,
    batch nvarchar(max) COLLATE Latin1_General_CI_AI NOT NULL
);

INSERT INTO #Clone (phase, obj_name, batch)
SELECT
    N'20_schema',
    QUOTENAME(x.sch),
    N'USE ' + QUOTENAME(@TargetDb) + N'; IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'''
        + REPLACE(x.sch, '''', '''''')
        + N''') EXEC(N''CREATE SCHEMA ' + QUOTENAME(x.sch) + N' AUTHORIZATION [dbo]'');'
FROM (
    SELECT sch FROM #Tables
    UNION
    SELECT sch FROM #Modules
    UNION
    SELECT sch FROM #Syn
) AS x
WHERE x.sch NOT IN (
    N'dbo', N'guest', N'INFORMATION_SCHEMA', N'sys',
    N'db_owner', N'db_accessadmin', N'db_securityadmin', N'db_ddladmin',
    N'db_backupoperator', N'db_datareader', N'db_datawriter',
    N'db_denydatareader', N'db_denydatawriter');

INSERT INTO #Clone (phase, obj_name, warning_level, warning_text, batch)
SELECT
    N'50_table',
    QUOTENAME(sch) + N'.' + QUOTENAME(tbl),
    CASE WHEN skip_data = 1 THEN N'info' ELSE NULL END,
    CASE WHEN skip_data = 1 THEN N'Structure only; rows skipped' ELSE NULL END,
    N'USE ' + QUOTENAME(@TargetDb) + N'; IF OBJECT_ID(N'''
        + REPLACE(QUOTENAME(@TargetDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl), '''', '''''')
        + N''', N''U'') IS NOT NULL DROP TABLE '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl)
        + N'; SELECT * INTO '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl)
        + N' FROM '
        + QUOTENAME(@SourceDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl)
        + CASE WHEN skip_data = 1 THEN N' WHERE 1 = 0' ELSE N'' END
        + N';'
FROM #Tables;

INSERT INTO #Clone (phase, obj_name, batch)
VALUES (
    N'51_catalog',
    N'[web].[user_tables]',
    N'USE ' + QUOTENAME(@TargetDb)
        + N'; IF OBJECT_ID(N''web.user_tables'', N''U'') IS NOT NULL'
        + N' DELETE FROM web.user_tables WHERE tabletype IN (0, 5, 417);'
);

INSERT INTO #Clone (phase, obj_name, batch)
SELECT
    N'55_default',
    QUOTENAME(sch) + N'.' + QUOTENAME(tbl) + N'.' + QUOTENAME(constraint_name),
    N'USE ' + QUOTENAME(@TargetDb) + N'; ALTER TABLE '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl)
        + N' ADD CONSTRAINT ' + QUOTENAME(constraint_name)
        + N' DEFAULT ' + definition + N' FOR ' + QUOTENAME(col_name) + N';'
FROM #Defaults;

INSERT INTO #Clone (phase, obj_name, batch)
SELECT
    N'56_check',
    QUOTENAME(sch) + N'.' + QUOTENAME(tbl) + N'.' + QUOTENAME(constraint_name),
    N'USE ' + QUOTENAME(@TargetDb) + N'; ALTER TABLE '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl)
        + CASE WHEN is_not_trusted = 1 OR is_disabled = 1 THEN N' WITH NOCHECK ' ELSE N' WITH CHECK ' END
        + N'ADD CONSTRAINT ' + QUOTENAME(constraint_name) + N' CHECK ' + definition + N';'
        + CASE WHEN is_disabled = 1 THEN
            N' ALTER TABLE ' + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl)
            + N' NOCHECK CONSTRAINT ' + QUOTENAME(constraint_name) + N';'
          ELSE N'' END
FROM #Checks;

;WITH idx AS (
    SELECT DISTINCT
        object_id, index_id, index_name, is_primary_key, is_unique_constraint, is_unique,
        index_type, is_disabled, filter_definition, fill_factor, is_padded, ignore_dup_key,
        allow_row_locks, allow_page_locks, compression_desc
    FROM #Ix
)
INSERT INTO #Clone (phase, obj_name, batch)
SELECT
    CASE WHEN i.index_type = 1 THEN N'60_key' ELSE N'61_index' END,
    QUOTENAME(t.sch) + N'.' + QUOTENAME(t.tbl) + N'.' + QUOTENAME(i.index_name),
    N'USE ' + QUOTENAME(@TargetDb) + N'; '
    + CASE
        WHEN i.is_primary_key = 1 THEN
            N'ALTER TABLE ' + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(t.sch) + N'.' + QUOTENAME(t.tbl)
            + N' ADD CONSTRAINT ' + QUOTENAME(i.index_name) + N' PRIMARY KEY '
            + CASE WHEN i.index_type = 1 THEN N'CLUSTERED ' ELSE N'NONCLUSTERED ' END
            + N'(' + keys.txt + N')'
        WHEN i.is_unique_constraint = 1 THEN
            N'ALTER TABLE ' + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(t.sch) + N'.' + QUOTENAME(t.tbl)
            + N' ADD CONSTRAINT ' + QUOTENAME(i.index_name) + N' UNIQUE '
            + CASE WHEN i.index_type = 1 THEN N'CLUSTERED ' ELSE N'NONCLUSTERED ' END
            + N'(' + keys.txt + N')'
        ELSE
            N'CREATE ' + CASE WHEN i.is_unique = 1 THEN N'UNIQUE ' ELSE N'' END
            + CASE WHEN i.index_type = 1 THEN N'CLUSTERED ' ELSE N'NONCLUSTERED ' END
            + N'INDEX ' + QUOTENAME(i.index_name) + N' ON '
            + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(t.sch) + N'.' + QUOTENAME(t.tbl)
            + N' (' + keys.txt + N')'
            + CASE WHEN inc.txt IS NOT NULL THEN N' INCLUDE (' + inc.txt + N')' ELSE N'' END
            + CASE WHEN i.filter_definition IS NOT NULL THEN N' WHERE ' + i.filter_definition ELSE N'' END
      END
    + CASE
        WHEN i.fill_factor NOT IN (0, 100)
          OR i.is_padded = 1
          OR i.ignore_dup_key = 1
          OR i.allow_row_locks = 0
          OR i.allow_page_locks = 0
          OR ISNULL(i.compression_desc, N'NONE') <> N'NONE'
        THEN N' WITH ('
            + STUFF(
                CASE WHEN i.is_padded = 1 THEN N', PAD_INDEX = ON' ELSE N'' END
                + CASE WHEN i.fill_factor NOT IN (0, 100) THEN N', FILLFACTOR = ' + CONVERT(nvarchar(3), i.fill_factor) ELSE N'' END
                + CASE WHEN i.ignore_dup_key = 1 THEN N', IGNORE_DUP_KEY = ON' ELSE N'' END
                + CASE WHEN i.allow_row_locks = 0 THEN N', ALLOW_ROW_LOCKS = OFF' ELSE N'' END
                + CASE WHEN i.allow_page_locks = 0 THEN N', ALLOW_PAGE_LOCKS = OFF' ELSE N'' END
                + CASE WHEN ISNULL(i.compression_desc, N'NONE') <> N'NONE' THEN N', DATA_COMPRESSION = ' + i.compression_desc ELSE N'' END
              , 1, 2, N'')
            + N')'
        ELSE N''
      END
    + N';'
    + CASE WHEN i.is_disabled = 1 THEN
        N' ALTER INDEX ' + QUOTENAME(i.index_name) + N' ON '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(t.sch) + N'.' + QUOTENAME(t.tbl) + N' DISABLE;'
      ELSE N'' END
FROM idx AS i
JOIN #Tables AS t ON t.object_id = i.object_id
CROSS APPLY (
    SELECT STUFF((
        SELECT N', ' + QUOTENAME(x.col_name) + CASE WHEN x.is_descending = 1 THEN N' DESC' ELSE N' ASC' END
        FROM #Ix AS x
        WHERE x.object_id = i.object_id AND x.index_id = i.index_id AND x.is_included = 0
        ORDER BY x.key_ordinal
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, N'') AS txt
) AS keys
OUTER APPLY (
    SELECT STUFF((
        SELECT N', ' + QUOTENAME(x.col_name)
        FROM #Ix AS x
        WHERE x.object_id = i.object_id AND x.index_id = i.index_id AND x.is_included = 1
        ORDER BY x.key_ordinal, x.col_name
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, N'') AS txt
) AS inc
WHERE keys.txt IS NOT NULL;

INSERT INTO #Clone (phase, obj_name, batch)
SELECT
    N'62_fk',
    QUOTENAME(f.sch) + N'.' + QUOTENAME(f.tbl) + N'.' + QUOTENAME(f.constraint_name),
    N'USE ' + QUOTENAME(@TargetDb) + N'; ALTER TABLE '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(f.sch) + N'.' + QUOTENAME(f.tbl)
        + CASE WHEN f.is_not_trusted = 1 OR f.is_disabled = 1 THEN N' WITH NOCHECK ' ELSE N' WITH CHECK ' END
        + N'ADD CONSTRAINT ' + QUOTENAME(f.constraint_name)
        + N' FOREIGN KEY (' + parent_cols.txt + N') REFERENCES '
        + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(f.ref_sch) + N'.' + QUOTENAME(f.ref_tbl)
        + N' (' + ref_cols.txt + N')'
        + CASE f.delete_action WHEN 1 THEN N' ON DELETE CASCADE' WHEN 2 THEN N' ON DELETE SET NULL' WHEN 3 THEN N' ON DELETE SET DEFAULT' ELSE N'' END
        + CASE f.update_action WHEN 1 THEN N' ON UPDATE CASCADE' WHEN 2 THEN N' ON UPDATE SET NULL' WHEN 3 THEN N' ON UPDATE SET DEFAULT' ELSE N'' END
        + N';'
        + CASE WHEN f.is_disabled = 1 THEN
            N' ALTER TABLE ' + QUOTENAME(@TargetDb) + N'.' + QUOTENAME(f.sch) + N'.' + QUOTENAME(f.tbl)
            + N' NOCHECK CONSTRAINT ' + QUOTENAME(f.constraint_name) + N';'
          ELSE N'' END
FROM #Fk AS f
CROSS APPLY (
    SELECT STUFF((
        SELECT N', ' + QUOTENAME(c.parent_col)
        FROM #FkCol AS c
        WHERE c.constraint_object_id = f.constraint_object_id
        ORDER BY c.constraint_column_id
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, N'') AS txt
) AS parent_cols
CROSS APPLY (
    SELECT STUFF((
        SELECT N', ' + QUOTENAME(c.ref_col)
        FROM #FkCol AS c
        WHERE c.constraint_object_id = f.constraint_object_id
        ORDER BY c.constraint_column_id
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, N'') AS txt
) AS ref_cols;

INSERT INTO #Clone (phase, obj_name, warning_level, warning_text, ansi_nulls, quoted_id, batch)
SELECT
    CASE m.obj_type
        WHEN N'V' THEN N'71_view'
        WHEN N'P' THEN N'72_proc'
        WHEN N'TR' THEN N'73_trigger'
        ELSE N'70_function'
    END,
    QUOTENAME(m.sch) + N'.' + QUOTENAME(m.obj_name),
    m.warning_level,
    m.warning_text,
    m.ansi_nulls,
    m.quoted_id,
    CASE
        WHEN m.definition IS NULL THEN N'-- skipped encrypted ' + QUOTENAME(m.sch) + N'.' + QUOTENAME(m.obj_name)
        ELSE m.definition
    END
FROM #Modules AS m;

INSERT INTO #Clone (phase, obj_name, warning_level, warning_text, batch)
SELECT
    N'74_synonym',
    QUOTENAME(sch) + N'.' + QUOTENAME(syn_name),
    warning_level,
    warning_text,
    N'USE ' + QUOTENAME(@TargetDb)
        + N'; IF OBJECT_ID(N''' + REPLACE(QUOTENAME(sch) + N'.' + QUOTENAME(syn_name), '''', '''''')
        + N''', N''SN'') IS NOT NULL DROP SYNONYM ' + QUOTENAME(sch) + N'.' + QUOTENAME(syn_name)
        + N'; CREATE SYNONYM ' + QUOTENAME(sch) + N'.' + QUOTENAME(syn_name)
        + N' FOR ' + base_object_name + N';'
FROM #Syn;

INSERT INTO #Clone (phase, obj_name, batch)
VALUES (
    N'90_stats',
    N'sp_updatestats',
    N'USE ' + QUOTENAME(@TargetDb) + N'; EXEC sys.sp_updatestats;'
);

SELECT @SkippedFileTables AS ts_es_file_tables_not_copied;

SELECT phase, COUNT(*) AS batches,
       SUM(CASE WHEN warning_level = N'review' THEN 1 ELSE 0 END) AS review_items,
       SUM(CASE WHEN warning_level = N'skip' THEN 1 ELSE 0 END) AS skipped
FROM #Clone
GROUP BY phase
ORDER BY MIN(seq);

SELECT seq, phase, obj_name, warning_text
FROM #Clone
WHERE warning_level = N'review'
ORDER BY seq;

/*
  #Clone remains for this SSMS session when @Execute = 0.
  Review one phase at a time, for example:
    SELECT seq, obj_name, batch FROM #Clone WHERE phase = N'72_proc' ORDER BY seq;
*/
IF @Execute = 0
    RETURN;

SET @sql = N'SELECT @n = COUNT(*) FROM ' + QUOTENAME(@TargetDb) + N'.sys.tables WHERE is_ms_shipped = 0;';
EXEC sys.sp_executesql @sql, N'@n int OUTPUT', @n OUTPUT;
IF @n > 0 AND @AllowNonEmpty = 0
BEGIN
    RAISERROR('ReMicsDev already has %d user tables. Set @AllowNonEmpty = 1 to drop them and reload.', 16, 1, @n);
    RETURN;
END
IF EXISTS (SELECT 1 FROM #Clone WHERE warning_level = N'review') AND @AcknowledgeWarnings = 0
BEGIN
    RAISERROR('Review rows are listed above. Set @AcknowledgeWarnings = 1 to run them.', 16, 1);
    RETURN;
END

SET DEADLOCK_PRIORITY LOW;

IF @SetSimpleRecovery = 1 AND @OriginalRecovery <> N'SIMPLE'
BEGIN
    SET @sql = N'ALTER DATABASE ' + QUOTENAME(@TargetDb) + N' SET RECOVERY SIMPLE;';
    EXEC sys.sp_executesql @sql;
END

/* Drops. The destination is empty on the first run. These make a reload possible. */
DECLARE @drop nvarchar(max);
DECLARE @dropId int;
DECLARE @guard int;
DECLARE @before int;
DECLARE @after int;
DECLARE @kind int;

IF OBJECT_ID('tempdb..#DropSql') IS NOT NULL DROP TABLE #DropSql;
CREATE TABLE #DropSql (
    drop_id int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    drop_sql nvarchar(max) NOT NULL
);
IF OBJECT_ID('tempdb..#DropRetry') IS NOT NULL DROP TABLE #DropRetry;
CREATE TABLE #DropRetry (
    drop_sql nvarchar(max) NOT NULL
);

SET @kind = 1;
WHILE @kind <= 6
BEGIN
    TRUNCATE TABLE #DropSql;
    SET @sql = CASE @kind
        WHEN 1 THEN N'
            SELECT N''ALTER TABLE '' + QUOTENAME(@tgt) + N''.''
                + QUOTENAME(OBJECT_SCHEMA_NAME(fk.parent_object_id, DB_ID(@tgt))) + N''.''
                + QUOTENAME(OBJECT_NAME(fk.parent_object_id, DB_ID(@tgt)))
                + N'' DROP CONSTRAINT '' + QUOTENAME(fk.name) + N'';''
            FROM ' + QUOTENAME(@TargetDb) + N'.sys.foreign_keys AS fk;'
        WHEN 2 THEN N'
            SELECT N''DROP VIEW '' + QUOTENAME(@tgt) + N''.''
                + QUOTENAME(OBJECT_SCHEMA_NAME(v.object_id, DB_ID(@tgt))) + N''.'' + QUOTENAME(v.name) + N'';''
            FROM ' + QUOTENAME(@TargetDb) + N'.sys.views AS v WHERE v.is_ms_shipped = 0;'
        WHEN 3 THEN N'
            SELECT N''DROP PROCEDURE '' + QUOTENAME(@tgt) + N''.''
                + QUOTENAME(OBJECT_SCHEMA_NAME(p.object_id, DB_ID(@tgt))) + N''.'' + QUOTENAME(p.name) + N'';''
            FROM ' + QUOTENAME(@TargetDb) + N'.sys.procedures AS p WHERE p.is_ms_shipped = 0;'
        WHEN 4 THEN N'
            SELECT CASE o.type WHEN ''TR'' THEN N''DROP TRIGGER '' ELSE N''DROP FUNCTION '' END
                + QUOTENAME(@tgt) + N''.''
                + QUOTENAME(OBJECT_SCHEMA_NAME(o.object_id, DB_ID(@tgt))) + N''.'' + QUOTENAME(o.name) + N'';''
            FROM ' + QUOTENAME(@TargetDb) + N'.sys.objects AS o
            WHERE o.is_ms_shipped = 0 AND o.type IN (''FN'',''IF'',''TF'',''TR'');'
        WHEN 5 THEN N'
            SELECT N''DROP SYNONYM '' + QUOTENAME(@tgt) + N''.''
                + QUOTENAME(OBJECT_SCHEMA_NAME(y.object_id, DB_ID(@tgt))) + N''.'' + QUOTENAME(y.name) + N'';''
            FROM ' + QUOTENAME(@TargetDb) + N'.sys.synonyms AS y;'
        ELSE N'
            SELECT N''DROP TABLE '' + QUOTENAME(@tgt) + N''.''
                + QUOTENAME(OBJECT_SCHEMA_NAME(t.object_id, DB_ID(@tgt))) + N''.'' + QUOTENAME(t.name) + N'';''
            FROM ' + QUOTENAME(@TargetDb) + N'.sys.tables AS t WHERE t.is_ms_shipped = 0;'
    END;
    INSERT INTO #DropSql (drop_sql) EXEC sys.sp_executesql @sql, N'@tgt sysname', @TargetDb;

    SET @guard = 0;
    WHILE EXISTS (SELECT 1 FROM #DropSql) AND @guard < 5
    BEGIN
        SET @guard = @guard + 1;
        SELECT @before = COUNT(*) FROM #DropSql;
        TRUNCATE TABLE #DropRetry;
        WHILE EXISTS (SELECT 1 FROM #DropSql)
        BEGIN
            SELECT TOP (1) @dropId = drop_id, @drop = drop_sql FROM #DropSql ORDER BY drop_id;
            DELETE FROM #DropSql WHERE drop_id = @dropId;
            BEGIN TRY
                EXEC sys.sp_executesql @drop;
            END TRY
            BEGIN CATCH
                INSERT INTO #DropRetry (drop_sql) VALUES (@drop);
            END CATCH
        END
        INSERT INTO #DropSql (drop_sql) SELECT drop_sql FROM #DropRetry;
        SELECT @after = COUNT(*) FROM #DropSql;
        IF @after = 0 OR @after >= @before BREAK;
    END
    SET @kind = @kind + 1;
END

IF OBJECT_ID('tempdb..#Ok') IS NOT NULL DROP TABLE #Ok;
CREATE TABLE #Ok (seq int NOT NULL PRIMARY KEY);
IF OBJECT_ID('tempdb..#Err') IS NOT NULL DROP TABLE #Err;
CREATE TABLE #Err (
    seq int NOT NULL PRIMARY KEY,
    phase nvarchar(40) NOT NULL,
    obj_name nvarchar(500) NOT NULL,
    error_message nvarchar(4000) NOT NULL
);

DECLARE @pass int = 1;
DECLARE @seq int;
DECLARE @phase nvarchar(40);
DECLARE @obj nvarchar(500);
DECLARE @batch nvarchar(max);
DECLARE @ansi bit;
DECLARE @qi bit;

WHILE @pass <= 5
BEGIN
    DECLARE batchc CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.seq, c.phase, c.obj_name, c.batch, c.ansi_nulls, c.quoted_id
        FROM #Clone AS c
        WHERE ISNULL(c.warning_level, N'') <> N'skip'
          AND NOT EXISTS (SELECT 1 FROM #Ok AS o WHERE o.seq = c.seq)
          AND (@pass = 1 OR c.phase IN (N'70_function', N'71_view', N'72_proc', N'73_trigger'))
        ORDER BY c.phase, c.seq;
    OPEN batchc;
    FETCH NEXT FROM batchc INTO @seq, @phase, @obj, @batch, @ansi, @qi;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        BEGIN TRY
            IF @phase IN (N'70_function', N'71_view', N'72_proc', N'73_trigger')
            BEGIN
                SET @sql = N'USE ' + QUOTENAME(@TargetDb)
                    + N'; SET ANSI_NULLS ' + CASE WHEN @ansi = 0 THEN N'OFF' ELSE N'ON' END
                    + N'; SET QUOTED_IDENTIFIER ' + CASE WHEN @qi = 0 THEN N'OFF' ELSE N'ON' END
                    + N'; EXEC (@module);';
                EXEC sys.sp_executesql @sql, N'@module nvarchar(max)', @batch;
            END
            ELSE
                EXEC sys.sp_executesql @batch;
            INSERT INTO #Ok (seq) VALUES (@seq);
            DELETE FROM #Err WHERE seq = @seq;
        END TRY
        BEGIN CATCH
            IF EXISTS (SELECT 1 FROM #Err WHERE seq = @seq)
                UPDATE #Err SET error_message = ERROR_MESSAGE() WHERE seq = @seq;
            ELSE
                INSERT INTO #Err (seq, phase, obj_name, error_message)
                VALUES (@seq, @phase, @obj, ERROR_MESSAGE());
        END CATCH
        FETCH NEXT FROM batchc INTO @seq, @phase, @obj, @batch, @ansi, @qi;
    END
    CLOSE batchc;
    DEALLOCATE batchc;

    IF @pass > 1 AND NOT EXISTS (
        SELECT 1
        FROM #Clone AS c
        WHERE c.phase IN (N'70_function', N'71_view', N'72_proc', N'73_trigger')
          AND NOT EXISTS (SELECT 1 FROM #Ok AS o WHERE o.seq = c.seq)
    )
        BREAK;
    SET @pass = @pass + 1;
END

IF @SetSimpleRecovery = 1 AND @OriginalRecovery <> N'SIMPLE'
BEGIN
    SET @sql = N'ALTER DATABASE ' + QUOTENAME(@TargetDb) + N' SET RECOVERY ' + @OriginalRecovery + N';';
    EXEC sys.sp_executesql @sql;
END

SELECT seq, phase, obj_name, error_message
FROM #Err
ORDER BY seq;

SET @sql = N'
SELECT TOP (200)
    COALESCE(s.sch, t.sch) AS sch,
    COALESCE(s.tbl, t.tbl) AS tbl,
    s.row_count AS source_rows,
    t.row_count AS target_rows
FROM (
    SELECT k.sch, k.tbl, SUM(CONVERT(bigint, p.row_count)) AS row_count
    FROM #Tables AS k
    JOIN ' + QUOTENAME(@SourceDb) + N'.sys.tables AS tb ON tb.object_id = k.object_id
    JOIN ' + QUOTENAME(@SourceDb) + N'.sys.dm_db_partition_stats AS p
        ON p.object_id = tb.object_id AND p.index_id IN (0, 1)
    GROUP BY k.sch, k.tbl
) AS s
FULL OUTER JOIN (
    SELECT sch.name AS sch, tb.name AS tbl, SUM(CONVERT(bigint, p.row_count)) AS row_count
    FROM ' + QUOTENAME(@TargetDb) + N'.sys.tables AS tb
    JOIN ' + QUOTENAME(@TargetDb) + N'.sys.schemas AS sch ON sch.schema_id = tb.schema_id
    JOIN ' + QUOTENAME(@TargetDb) + N'.sys.dm_db_partition_stats AS p
        ON p.object_id = tb.object_id AND p.index_id IN (0, 1)
    WHERE tb.is_ms_shipped = 0
    GROUP BY sch.name, tb.name
) AS t ON t.sch = s.sch AND t.tbl = s.tbl
WHERE ISNULL(s.row_count, -1) <> ISNULL(t.row_count, -1)
  AND NOT EXISTS (
      SELECT 1 FROM #SkipData AS k
      WHERE k.sch = COALESCE(s.sch, t.sch) AND k.tbl = COALESCE(s.tbl, t.tbl) AND ISNULL(t.row_count, 0) = 0
  )
ORDER BY sch, tbl;';
EXEC sys.sp_executesql @sql;
