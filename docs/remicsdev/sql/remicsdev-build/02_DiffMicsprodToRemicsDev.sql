/*
  Build the ReMicsDev overlay from the development instance.

  Where:  SSMS on EC2AMAZ-9DKDM82\REMICS_DEV.
  Reads:  micsprod (baseline) and RemicsDev (website database with the updates).
  Writes: nothing in either database. SQL files are written under @OutDir
  on this SQL Server (default D:\Temp\ReMicsDevOverlay). Each file is a
  separate script, in name order, and each OLE write stays under 3500
  characters so a long module is not sent in one call.

  ReMicsProd is the LAML database. It does not contain the website queues,
  web.tsip_run, or web.ReconcileUserTables. Leave @DesiredDb = RemicsDev
  unless you have a different pair in mind.

  Company working tables that exist only on RemicsDev (venn, hulme, frse, ...)
  are not scripted. Those are dev test files. Production rows come from the
  micsprod clone.

  TS and ES user-file tables are ignored in every schema, same as the clone:
  ft_* (TS file), fe_* (ES file), tp_* (parm), tt_* and te_* (the latest run).
  Triggers on those tables are ignored too. SDF tables (su_*) are still
  compared when their schema is in the allow-list.

  This script scripts:
    - views, procedures, functions, and triggers that are new or different
      in the allow-list schemas and in dbo
    - tables in the schema allow-list that are not on micsprod (no rows, except #SeedExact)
    - columns and indexes on those allow-list tables that are not on micsprod

  Company schemas (hulme, frse, venn, and the rest) keep the modules copied
  by the clone. Their development copies call file tables and types that are
  not on micsprod, so creating them fails.
  Run the .sql files in name order on WIN-P1HBPCLS6V4, database ReMicsDev,
  after 01_CloneMicsprodToReMicsDev.sql. overlay_000_index.txt is the list.
  From another computer the folder is \\EC2AMAZ-9DKDM82\D$\Temp\ReMicsDevOverlay
  when @OutDir is left at the default. Do not put these files in the repo.

  Each generated file is one batch. There is no GO. The file declares
  @overlayDb, compares it to ReMicsDev, and RETURN leaves the file when the
  database is wrong. RAISERROR is given that variable. It cannot take DB_NAME()
  as an argument. Views, procedures, functions, and triggers are created with
  EXEC so CREATE can follow the database check in the same batch.

  Keys and indexes are their own file. Each statement checks sys.indexes
  first. An index is skipped when its name is already on the table. A primary
  key is also skipped when the table already has one. A clustered index is
  skipped when the table already has a clustered index.

  Each file turns QUOTED_IDENTIFIER and the other ANSI settings on. Filtered
  indexes, and indexes on computed columns, fail when QUOTED_IDENTIFIER is off.
*/
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

DECLARE @BaselineDb sysname = N'micsprod';
DECLARE @DesiredDb sysname = N'RemicsDev';
DECLARE @ApplyToDb sysname = N'ReMicsDev';
DECLARE @SeedMaxRows int = 500;
/* On this SQL Server. A new file starts when the next object would pass @MaxFileChars. */
DECLARE @OutDir nvarchar(400) = N'D:\Temp\ReMicsDevOverlay';
DECLARE @MaxFileChars int = 100000;

DECLARE @sql nvarchar(max);
DECLARE @catErr int;
DECLARE @q nchar(1) = CHAR(39);

IF DB_ID(@BaselineDb) IS NULL OR DB_ID(@DesiredDb) IS NULL
BEGIN
    RAISERROR('Baseline or desired database is not on this instance (%s).', 16, 1, @@SERVERNAME);
    RETURN;
END
IF @BaselineDb = @DesiredDb
BEGIN
    RAISERROR('Baseline and desired are the same database.', 16, 1);
    RETURN;
END
IF @@SERVERNAME = N'WIN-P1HBPCLS6V4\PRODSQL'
BEGIN
    RAISERROR('Run this diff on the development instance. Production ReMicsDev does not hold the website updates.', 16, 1);
    RETURN;
END

IF OBJECT_ID('tempdb..#Exclude') IS NOT NULL DROP TABLE #Exclude;
CREATE TABLE #Exclude (pattern nvarchar(256) COLLATE Latin1_General_CI_AI NOT NULL PRIMARY KEY);
INSERT INTO #Exclude (pattern) VALUES
    (N'web.gate_f_%'),
    (N'web.RunGateF%'),
    (N'web.SendGateF%'),
    (N'web.UserDetails_devtest%'),
    (N'tsip_archive.%'),
    (N'%.ft[_]%'),
    (N'%.fe[_]%'),
    (N'%.tp[_]%'),
    (N'%.tt[_]%'),
    (N'%.te[_]%'),
    /* Renamed copy of dbo.rctldump. Its text still says CREATE PROCEDURE
       dbo.rctldump and reads main.mt_site.licence, which is not a column. */
    (N'dbo.rctldump2016');

IF OBJECT_ID('tempdb..#AllowSchema') IS NOT NULL DROP TABLE #AllowSchema;
CREATE TABLE #AllowSchema (sch sysname COLLATE Latin1_General_CI_AI NOT NULL PRIMARY KEY);
INSERT INTO #AllowSchema (sch) VALUES
    (N'web'), (N'adm'), (N'acct'), (N'releases'), (N'tabledef'), (N'versioninfo');

/* Optional single tables outside the allow-list. */
IF OBJECT_ID('tempdb..#ExtraTable') IS NOT NULL DROP TABLE #ExtraTable;
CREATE TABLE #ExtraTable (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    PRIMARY KEY (sch, tbl)
);

IF OBJECT_ID('tempdb..#SeedExact') IS NOT NULL DROP TABLE #SeedExact;
CREATE TABLE #SeedExact (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    PRIMARY KEY (sch, tbl)
);
INSERT INTO #SeedExact (sch, tbl) VALUES
    (N'adm', N'fees'),
    (N'adm', N'feerx1'),
    (N'adm', N'feerx2'),
    (N'adm', N'feetx1'),
    (N'adm', N'feetx2'),
    (N'adm', N'pcn_account_details'),
    (N'releases', N'modversions');

IF OBJECT_ID('tempdb..#NeverSeed') IS NOT NULL DROP TABLE #NeverSeed;
CREATE TABLE #NeverSeed (pattern nvarchar(256) COLLATE Latin1_General_CI_AI NOT NULL PRIMARY KEY);
INSERT INTO #NeverSeed (pattern) VALUES
    (N'adm.t_EmailQueue'),
    (N'adm.t_EmailQueue_local'),
    (N'adm.t_UpdateQueue_local'),
    (N'adm.t_InboxProcessing_local'),
    (N'web.tsip_%'),
    (N'web.dblogger%'),
    (N'web.debuglogs'),
    (N'web.menulogs'),
    (N'web.user_tables_reconcile_%'),
    (N'web.gate_f_%');

IF OBJECT_ID('tempdb..#Mod') IS NOT NULL DROP TABLE #Mod;
CREATE TABLE #Mod (
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    obj_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    obj_type char(2) NOT NULL,
    ansi_nulls bit NULL,
    quoted_id bit NULL,
    definition nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    base_definition nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    why nvarchar(40) NOT NULL
);

IF OBJECT_ID('tempdb..#NewTable') IS NOT NULL DROP TABLE #NewTable;
CREATE TABLE #NewTable (
    object_id int NOT NULL PRIMARY KEY,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    row_count bigint NOT NULL
);

IF OBJECT_ID('tempdb..#ColLine') IS NOT NULL DROP TABLE #ColLine;
CREATE TABLE #ColLine (
    object_id int NOT NULL,
    column_id int NOT NULL,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    col_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    line nvarchar(max) COLLATE Latin1_General_CI_AI NOT NULL,
    is_identity bit NOT NULL,
    PRIMARY KEY (object_id, column_id)
);

IF OBJECT_ID('tempdb..#Ix') IS NOT NULL DROP TABLE #Ix;
CREATE TABLE #Ix (
    object_id int NOT NULL,
    index_id int NOT NULL,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    index_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    is_primary_key bit NOT NULL,
    is_unique_constraint bit NOT NULL,
    is_unique bit NOT NULL,
    index_type tinyint NOT NULL,
    filter_definition nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    key_ordinal int NOT NULL,
    is_included bit NOT NULL,
    is_descending bit NOT NULL,
    col_name sysname COLLATE Latin1_General_CI_AI NOT NULL
);

IF OBJECT_ID('tempdb..#Overlay') IS NOT NULL DROP TABLE #Overlay;
CREATE TABLE #Overlay (
    seq int IDENTITY(1,1) NOT NULL PRIMARY KEY,
    phase nvarchar(40) NOT NULL,
    obj_name nvarchar(500) NOT NULL,
    warning_text nvarchar(400) NULL,
    batch nvarchar(max) NOT NULL
);

SET @sql = N'
INSERT INTO #Mod (sch, obj_name, obj_type, ansi_nulls, quoted_id, definition, base_definition, why)
SELECT
    s.name, o.name, o.type, m.uses_ansi_nulls, m.uses_quoted_identifier, m.definition, bm.definition,
    CASE WHEN bo.object_id IS NULL THEN N''new'' ELSE N''changed'' END
FROM ' + QUOTENAME(@DesiredDb) + N'.sys.sql_modules AS m
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.objects AS o ON o.object_id = m.object_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.schemas AS s ON s.schema_id = o.schema_id
LEFT JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.schemas AS bs ON bs.name = s.name
LEFT JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.objects AS bo
    ON bo.schema_id = bs.schema_id AND bo.name = o.name AND bo.type = o.type
LEFT JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.sql_modules AS bm ON bm.object_id = bo.object_id
WHERE o.is_ms_shipped = 0
  AND o.type IN (''P'', ''V'', ''FN'', ''IF'', ''TF'', ''TR'')
  AND m.definition IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM #Exclude AS e WHERE (s.name + N''.'' + o.name) LIKE e.pattern)
  AND NOT EXISTS (
      SELECT 1
      FROM ' + QUOTENAME(@DesiredDb) + N'.sys.tables AS pt
      WHERE pt.object_id = o.parent_object_id
        AND (
            pt.name LIKE N''ft[_]%'' OR pt.name LIKE N''fe[_]%''
            OR pt.name LIKE N''tp[_]%'' OR pt.name LIKE N''tt[_]%''
            OR pt.name LIKE N''te[_]%''
        )
  )
  AND (
      EXISTS (SELECT 1 FROM #AllowSchema AS a WHERE a.sch = s.name)
      OR s.name = N''dbo''
  )
  AND (
      bo.object_id IS NULL
      OR REPLACE(REPLACE(REPLACE(m.definition, CHAR(13) + CHAR(10), CHAR(10)), CHAR(13), CHAR(10)), CHAR(10), N'''')
         <> REPLACE(REPLACE(REPLACE(ISNULL(bm.definition, N''''), CHAR(13) + CHAR(10), CHAR(10)), CHAR(13), CHAR(10)), CHAR(10), N'''')
  );';
EXEC sys.sp_executesql @sql;
SET @catErr = @@ERROR;
IF @catErr <> 0
BEGIN
    RAISERROR('A catalog read failed (%d). No overlay was returned.', 16, 1, @catErr);
    RETURN;
END

SET @sql = N'
INSERT INTO #NewTable (object_id, sch, tbl, row_count)
SELECT t.object_id, s.name, t.name, ISNULL(SUM(CONVERT(bigint, p.row_count)), 0)
FROM ' + QUOTENAME(@DesiredDb) + N'.sys.tables AS t
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
LEFT JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.dm_db_partition_stats AS p
    ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE t.is_ms_shipped = 0
  AND (
      EXISTS (SELECT 1 FROM #AllowSchema AS a WHERE a.sch = s.name)
      OR EXISTS (SELECT 1 FROM #ExtraTable AS x WHERE x.sch = s.name AND x.tbl = t.name)
  )
  AND NOT EXISTS (
      SELECT 1
      FROM ' + QUOTENAME(@BaselineDb) + N'.sys.tables AS bt
      JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.schemas AS bs ON bs.schema_id = bt.schema_id
      WHERE bs.name = s.name AND bt.name = t.name
  )
  AND NOT EXISTS (SELECT 1 FROM #Exclude AS e WHERE (s.name + N''.'' + t.name) LIKE e.pattern)
GROUP BY t.object_id, s.name, t.name;';
EXEC sys.sp_executesql @sql;
SET @catErr = @@ERROR;
IF @catErr <> 0
BEGIN
    RAISERROR('A catalog read failed (%d). No overlay was returned.', 16, 1, @catErr);
    RETURN;
END

IF OBJECT_ID('tempdb..#ColMeta') IS NOT NULL DROP TABLE #ColMeta;
CREATE TABLE #ColMeta (
    object_id int NOT NULL,
    column_id int NOT NULL,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    col_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    is_computed bit NOT NULL,
    computed_def nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    is_persisted bit NOT NULL,
    is_identity bit NOT NULL,
    seed_value nvarchar(40) COLLATE Latin1_General_CI_AI NULL,
    incr_value nvarchar(40) COLLATE Latin1_General_CI_AI NULL,
    is_nullable bit NOT NULL,
    is_sparse bit NOT NULL,
    is_rowguidcol bit NOT NULL,
    collation_name sysname COLLATE Latin1_General_CI_AI NULL,
    is_user_type bit NOT NULL,
    type_schema sysname COLLATE Latin1_General_CI_AI NULL,
    declared_type sysname COLLATE Latin1_General_CI_AI NOT NULL,
    base_type sysname COLLATE Latin1_General_CI_AI NOT NULL,
    max_length smallint NOT NULL,
    prec tinyint NOT NULL,
    scale tinyint NOT NULL,
    default_name sysname COLLATE Latin1_General_CI_AI NULL,
    default_def nvarchar(max) COLLATE Latin1_General_CI_AI NULL,
    PRIMARY KEY (object_id, column_id)
);

SET @sql = N'
INSERT INTO #ColMeta (
    object_id, column_id, sch, tbl, col_name, is_computed, computed_def, is_persisted,
    is_identity, seed_value, incr_value, is_nullable, is_sparse, is_rowguidcol, collation_name,
    is_user_type, type_schema, declared_type, base_type, max_length, prec, scale, default_name, default_def)
SELECT
    c.object_id, c.column_id, s.name, t.name, c.name,
    c.is_computed, cc.definition, ISNULL(cc.is_persisted, 0),
    CASE WHEN ic.object_id IS NOT NULL THEN 1 ELSE 0 END,
    CONVERT(nvarchar(40), ic.seed_value), CONVERT(nvarchar(40), ic.increment_value),
    c.is_nullable, c.is_sparse, c.is_rowguidcol, c.collation_name,
    ty.is_user_defined, tys.name, ty.name, bt.name, c.max_length, c.precision, c.scale,
    dc.name, dc.definition
FROM ' + QUOTENAME(@DesiredDb) + N'.sys.columns AS c
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.tables AS t ON t.object_id = c.object_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.types AS ty ON ty.user_type_id = c.user_type_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.types AS bt ON bt.user_type_id = c.system_type_id AND bt.is_user_defined = 0
LEFT JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.schemas AS tys ON tys.schema_id = ty.schema_id
LEFT JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.computed_columns AS cc
    ON cc.object_id = c.object_id AND cc.column_id = c.column_id
LEFT JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.identity_columns AS ic
    ON ic.object_id = c.object_id AND ic.column_id = c.column_id
LEFT JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.default_constraints AS dc
    ON dc.parent_object_id = c.object_id AND dc.parent_column_id = c.column_id
WHERE t.is_ms_shipped = 0
  AND (
      EXISTS (SELECT 1 FROM #NewTable AS n WHERE n.object_id = t.object_id)
      OR (
          (
              EXISTS (SELECT 1 FROM #AllowSchema AS a WHERE a.sch = s.name)
              OR EXISTS (SELECT 1 FROM #ExtraTable AS x WHERE x.sch = s.name AND x.tbl = t.name)
          )
          AND NOT EXISTS (SELECT 1 FROM #Exclude AS e WHERE (s.name + N''.'' + t.name) LIKE e.pattern)
          AND NOT EXISTS (
              SELECT 1
              FROM ' + QUOTENAME(@BaselineDb) + N'.sys.columns AS bc
              JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.tables AS bt ON bt.object_id = bc.object_id
              JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.schemas AS bs ON bs.schema_id = bt.schema_id
              WHERE bs.name = s.name AND bt.name = t.name AND bc.name = c.name
          )
          AND EXISTS (
              SELECT 1
              FROM ' + QUOTENAME(@BaselineDb) + N'.sys.tables AS bt2
              JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.schemas AS bs2 ON bs2.schema_id = bt2.schema_id
              WHERE bs2.name = s.name AND bt2.name = t.name
          )
      )
  );';
EXEC sys.sp_executesql @sql;
SET @catErr = @@ERROR;
IF @catErr <> 0
BEGIN
    RAISERROR('A catalog read failed (%d). No overlay was returned.', 16, 1, @catErr);
    RETURN;
END

INSERT INTO #ColLine (object_id, column_id, sch, tbl, col_name, line, is_identity)
SELECT
    object_id, column_id, sch, tbl, col_name,
    QUOTENAME(col_name) + N' ' +
    CASE
        WHEN is_computed = 1 THEN
            N'AS ' + computed_def
            + CASE WHEN is_persisted = 1 THEN N' PERSISTED' ELSE N'' END
            + CASE WHEN is_persisted = 1 AND is_nullable = 0 THEN N' NOT NULL' ELSE N'' END
        ELSE
            CASE
                WHEN is_user_type = 1 THEN QUOTENAME(type_schema) + N'.' + QUOTENAME(declared_type)
                WHEN base_type IN (N'varchar', N'char', N'varbinary', N'binary') THEN
                    base_type + CASE WHEN max_length = -1 THEN N'(max)' ELSE N'(' + CONVERT(nvarchar(10), max_length) + N')' END
                WHEN base_type IN (N'nvarchar', N'nchar') THEN
                    base_type + CASE WHEN max_length = -1 THEN N'(max)' ELSE N'(' + CONVERT(nvarchar(10), max_length / 2) + N')' END
                WHEN base_type IN (N'decimal', N'numeric') THEN
                    base_type + N'(' + CONVERT(nvarchar(10), prec) + N',' + CONVERT(nvarchar(10), scale) + N')'
                WHEN base_type IN (N'datetime2', N'datetimeoffset', N'time') THEN
                    base_type + N'(' + CONVERT(nvarchar(10), scale) + N')'
                WHEN base_type = N'float' AND prec <> 53 THEN
                    N'float(' + CONVERT(nvarchar(10), prec) + N')'
                ELSE base_type
            END
            + CASE WHEN is_identity = 1 THEN N' IDENTITY(' + seed_value + N',' + incr_value + N')' ELSE N'' END
            + CASE WHEN collation_name IS NOT NULL THEN N' COLLATE ' + collation_name ELSE N'' END
            + CASE WHEN is_sparse = 1 THEN N' SPARSE' ELSE N'' END
            + CASE WHEN is_rowguidcol = 1 THEN N' ROWGUIDCOL' ELSE N'' END
            + CASE WHEN is_nullable = 1 THEN N' NULL' ELSE N' NOT NULL' END
            + CASE WHEN default_def IS NOT NULL THEN N' CONSTRAINT ' + QUOTENAME(default_name) + N' DEFAULT ' + default_def ELSE N'' END
    END,
    is_identity
FROM #ColMeta;

SET @sql = N'
INSERT INTO #Ix (
    object_id, index_id, sch, tbl, index_name, is_primary_key, is_unique_constraint, is_unique,
    index_type, filter_definition, key_ordinal, is_included, is_descending, col_name)
SELECT
    i.object_id, i.index_id, s.name, t.name, i.name, i.is_primary_key, i.is_unique_constraint, i.is_unique,
    i.type, i.filter_definition, ic.key_ordinal, ic.is_included_column, ic.is_descending_key, c.name
FROM ' + QUOTENAME(@DesiredDb) + N'.sys.indexes AS i
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.tables AS t ON t.object_id = i.object_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.index_columns AS ic
    ON ic.object_id = i.object_id AND ic.index_id = i.index_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.columns AS c
    ON c.object_id = ic.object_id AND c.column_id = ic.column_id
WHERE i.type IN (1, 2) AND i.is_hypothetical = 0 AND i.name IS NOT NULL
  AND (
      EXISTS (SELECT 1 FROM #AllowSchema AS a WHERE a.sch = s.name)
      OR EXISTS (SELECT 1 FROM #ExtraTable AS x WHERE x.sch = s.name AND x.tbl = t.name)
  )
  AND NOT EXISTS (SELECT 1 FROM #Exclude AS e WHERE (s.name + N''.'' + t.name) LIKE e.pattern)
  AND NOT EXISTS (
      SELECT 1
      FROM ' + QUOTENAME(@BaselineDb) + N'.sys.indexes AS bi
      JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.tables AS bt ON bt.object_id = bi.object_id
      JOIN ' + QUOTENAME(@BaselineDb) + N'.sys.schemas AS bs ON bs.schema_id = bt.schema_id
      WHERE bs.name = s.name AND bt.name = t.name AND bi.name = i.name
  );';
EXEC sys.sp_executesql @sql;
SET @catErr = @@ERROR;
IF @catErr <> 0
BEGIN
    RAISERROR('A catalog read failed (%d). No overlay was returned.', 16, 1, @catErr);
    RETURN;
END

IF OBJECT_ID('tempdb..#NeedSchema') IS NOT NULL DROP TABLE #NeedSchema;
CREATE TABLE #NeedSchema (sch sysname COLLATE Latin1_General_CI_AI NOT NULL PRIMARY KEY);

SET @sql = N'
INSERT INTO #NeedSchema (sch)
SELECT x.sch
FROM (
    SELECT sch FROM #NewTable
    UNION
    SELECT sch FROM #Mod
) AS x
WHERE x.sch NOT IN (
    N''dbo'', N''guest'', N''INFORMATION_SCHEMA'', N''sys'',
    N''db_owner'', N''db_accessadmin'', N''db_securityadmin'', N''db_ddladmin'',
    N''db_backupoperator'', N''db_datareader'', N''db_datawriter'',
    N''db_denydatareader'', N''db_denydatawriter'')
  AND NOT EXISTS (
      SELECT 1 FROM ' + QUOTENAME(@BaselineDb) + N'.sys.schemas AS b WHERE b.name = x.sch
  );';
EXEC sys.sp_executesql @sql;
SET @catErr = @@ERROR;
IF @catErr <> 0
BEGIN
    RAISERROR('A catalog read failed (%d). No overlay was returned.', 16, 1, @catErr);
    RETURN;
END

INSERT INTO #Overlay (phase, obj_name, batch)
SELECT
    N'20_schema',
    QUOTENAME(sch),
    N'IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N''' + REPLACE(sch, '''', '''''')
        + N''') EXEC(N''CREATE SCHEMA ' + QUOTENAME(sch) + N' AUTHORIZATION [dbo]'');'
FROM #NeedSchema;

DECLARE @obj int;
DECLARE @sch sysname;
DECLARE @tbl sysname;
DECLARE @cols nvarchar(max);
DECLARE @batch nvarchar(max);

DECLARE tabc CURSOR LOCAL FAST_FORWARD FOR
    SELECT object_id, sch, tbl FROM #NewTable ORDER BY sch, tbl;
OPEN tabc;
FETCH NEXT FROM tabc INTO @obj, @sch, @tbl;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @cols = NULL;
    SELECT @cols = STUFF((
        SELECT N',' + CHAR(10) + N'    ' + line
        FROM #ColLine
        WHERE object_id = @obj
        ORDER BY column_id
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 1, N'');

    SET @batch =
        N'IF OBJECT_ID(N''' + REPLACE(QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl), '''', '''''')
        + N''', N''U'') IS NOT NULL DROP TABLE ' + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N';'
        + CHAR(10) + N'CREATE TABLE ' + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N' ('
        + ISNULL(@cols, N'') + CHAR(10) + N');';

    INSERT INTO #Overlay (phase, obj_name, batch)
    VALUES (N'50_table', QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl), @batch);

    FETCH NEXT FROM tabc INTO @obj, @sch, @tbl;
END
CLOSE tabc;
DEALLOCATE tabc;

INSERT INTO #Overlay (phase, obj_name, warning_text, batch)
SELECT
    N'51_column',
    QUOTENAME(sch) + N'.' + QUOTENAME(tbl) + N'.' + QUOTENAME(col_name),
    CASE WHEN is_identity = 1 THEN N'Identity column added to a table that already has rows' ELSE NULL END,
    N'ALTER TABLE ' + QUOTENAME(sch) + N'.' + QUOTENAME(tbl) + N' ADD ' + line + N';'
FROM #ColLine
WHERE NOT EXISTS (SELECT 1 FROM #NewTable AS n WHERE n.object_id = #ColLine.object_id);

;WITH idx AS (
    SELECT DISTINCT
        object_id, index_id, sch, tbl, index_name, is_primary_key, is_unique_constraint,
        is_unique, index_type, filter_definition
    FROM #Ix
)
INSERT INTO #Overlay (phase, obj_name, batch)
SELECT
    CASE WHEN i.index_type = 1 OR i.is_primary_key = 1 THEN N'60_key' ELSE N'61_index' END,
    QUOTENAME(i.sch) + N'.' + QUOTENAME(i.tbl) + N'.' + QUOTENAME(i.index_name),
    N'IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'''
        + idq.objn + N''') AND name = N''' + idq.ixn + N''')'
    + CASE WHEN i.is_primary_key = 1 THEN
        N' AND NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'''
        + idq.objn + N''') AND is_primary_key = 1)'
      ELSE N'' END
    + CASE WHEN i.index_type = 1 THEN
        N' AND NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'''
        + idq.objn + N''') AND type = 1)'
      ELSE N'' END
    + CHAR(13) + CHAR(10) + N'BEGIN' + CHAR(13) + CHAR(10) + N'    '
    + CASE
        WHEN i.is_primary_key = 1 THEN
            N'ALTER TABLE ' + QUOTENAME(i.sch) + N'.' + QUOTENAME(i.tbl)
            + N' ADD CONSTRAINT ' + QUOTENAME(i.index_name) + N' PRIMARY KEY '
            + CASE WHEN i.index_type = 1 THEN N'CLUSTERED ' ELSE N'NONCLUSTERED ' END
            + N'(' + keys.txt + N');'
        WHEN i.is_unique_constraint = 1 THEN
            N'ALTER TABLE ' + QUOTENAME(i.sch) + N'.' + QUOTENAME(i.tbl)
            + N' ADD CONSTRAINT ' + QUOTENAME(i.index_name) + N' UNIQUE '
            + CASE WHEN i.index_type = 1 THEN N'CLUSTERED ' ELSE N'NONCLUSTERED ' END
            + N'(' + keys.txt + N');'
        ELSE
            N'CREATE ' + CASE WHEN i.is_unique = 1 THEN N'UNIQUE ' ELSE N'' END
            + CASE WHEN i.index_type = 1 THEN N'CLUSTERED ' ELSE N'NONCLUSTERED ' END
            + N'INDEX ' + QUOTENAME(i.index_name) + N' ON '
            + QUOTENAME(i.sch) + N'.' + QUOTENAME(i.tbl)
            + N' (' + keys.txt + N')'
            + CASE WHEN inc.txt IS NOT NULL THEN N' INCLUDE (' + inc.txt + N')' ELSE N'' END
            + CASE WHEN i.filter_definition IS NOT NULL THEN N' WHERE ' + i.filter_definition ELSE N'' END
            + N';'
    END
    + CHAR(13) + CHAR(10) + N'END'
FROM idx AS i
CROSS APPLY (
    SELECT
        REPLACE(QUOTENAME(i.sch) + N'.' + QUOTENAME(i.tbl), '''', '''''') AS objn,
        REPLACE(i.index_name, '''', '''''') AS ixn
) AS idq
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
        ORDER BY x.col_name
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, N'') AS txt
) AS inc
WHERE keys.txt IS NOT NULL;

/* Modules. Drop, session settings, and CREATE stay in this batch. EXEC keeps CREATE legal after the database check. */
DECLARE @objName sysname;
DECLARE @objType char(2);
DECLARE @ansi bit;
DECLARE @qi bit;
DECLARE @def nvarchar(max);
DECLARE @why nvarchar(40);
DECLARE @warn nvarchar(400);
DECLARE @dropKind nvarchar(20);
DECLARE @typeCode nvarchar(10);
DECLARE @pat nvarchar(80);
DECLARE @repl nvarchar(80);
DECLARE @at int;

DECLARE modc CURSOR LOCAL FAST_FORWARD FOR
    SELECT sch, obj_name, obj_type, ansi_nulls, quoted_id, definition, why
    FROM #Mod
    ORDER BY
        CASE obj_type WHEN 'FN' THEN 1 WHEN 'IF' THEN 1 WHEN 'TF' THEN 1 WHEN 'V' THEN 2 WHEN 'P' THEN 3 ELSE 4 END,
        sch, obj_name;
OPEN modc;
FETCH NEXT FROM modc INTO @sch, @objName, @objType, @ansi, @qi, @def, @why;
WHILE @@FETCH_STATUS = 0
BEGIN
    DECLARE patc CURSOR LOCAL FAST_FORWARD FOR
        SELECT pattern, replacement FROM (VALUES
            (N'CREATE OR ALTER PROCEDURE', N'CREATE PROCEDURE'),
            (N'CREATE OR ALTER PROC', N'CREATE PROC'),
            (N'CREATE OR ALTER FUNCTION', N'CREATE FUNCTION'),
            (N'CREATE OR ALTER VIEW', N'CREATE VIEW'),
            (N'CREATE OR ALTER TRIGGER', N'CREATE TRIGGER')
        ) AS v(pattern, replacement);
    OPEN patc;
    FETCH NEXT FROM patc INTO @pat, @repl;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @at = PATINDEX(N'%' + @pat + N'%', @def);
        IF @at > 0 AND @at < 800
            SET @def = STUFF(@def, @at, LEN(@pat), @repl);
        FETCH NEXT FROM patc INTO @pat, @repl;
    END
    CLOSE patc;
    DEALLOCATE patc;

    SET @warn = NULL;
    IF @def LIKE N'%CLOUDMICSDEV%'
        OR @def LIKE N'%[[]micsprod]%'
        OR @def LIKE N'%micsprod.%'
        OR @def LIKE N'%STRING_SPLIT%'
        OR @def LIKE N'%STRING_AGG%'
        OR @def LIKE N'%OPENJSON%'
        OR @def LIKE N'%CONCAT_WS%'
        OR @def LIKE N'%JSON_VALUE%'
        OR @def LIKE N'%AT TIME ZONE%'
        OR @def LIKE N'%CREATE OR ALTER%'
        SET @warn = N'Review before apply on SQL Server 2014';

    SET @dropKind = CASE @objType
        WHEN 'P' THEN N'PROCEDURE'
        WHEN 'V' THEN N'VIEW'
        WHEN 'TR' THEN N'TRIGGER'
        ELSE N'FUNCTION'
    END;
    SET @typeCode = RTRIM(@objType);

    INSERT INTO #Overlay (phase, obj_name, warning_text, batch)
    VALUES (
        N'71_module',
        QUOTENAME(@sch) + N'.' + QUOTENAME(@objName),
        @warn,
        N'IF OBJECT_ID(N''' + REPLACE(QUOTENAME(@sch) + N'.' + QUOTENAME(@objName), '''', '''''')
            + N''', N''' + @typeCode + N''') IS NOT NULL DROP ' + @dropKind + N' '
            + QUOTENAME(@sch) + N'.' + QUOTENAME(@objName) + N';'
            + CHAR(13) + CHAR(10) + N'SET ANSI_NULLS ' + CASE WHEN @ansi = 0 THEN N'OFF' ELSE N'ON' END + N';'
            + CHAR(13) + CHAR(10) + N'SET QUOTED_IDENTIFIER ' + CASE WHEN @qi = 0 THEN N'OFF' ELSE N'ON' END + N';'
            + CHAR(13) + CHAR(10) + N'EXEC(N' + @q + REPLACE(@def, @q, @q + @q) + @q + N');'
    );

    FETCH NEXT FROM modc INTO @sch, @objName, @objType, @ansi, @qi, @def, @why;
END
CLOSE modc;
DEALLOCATE modc;

/* Seed rows for the short reference list. Queues and archives are never seeded. */
IF OBJECT_ID('tempdb..#SeedCol') IS NOT NULL DROP TABLE #SeedCol;
CREATE TABLE #SeedCol (
    object_id int NOT NULL,
    column_id int NOT NULL,
    sch sysname COLLATE Latin1_General_CI_AI NOT NULL,
    tbl sysname COLLATE Latin1_General_CI_AI NOT NULL,
    col_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    type_name sysname COLLATE Latin1_General_CI_AI NOT NULL,
    is_identity bit NOT NULL,
    PRIMARY KEY (object_id, column_id)
);

SET @sql = N'
INSERT INTO #SeedCol (object_id, column_id, sch, tbl, col_name, type_name, is_identity)
SELECT c.object_id, c.column_id, s.name, t.name, c.name, bt.name,
       CASE WHEN ic.object_id IS NOT NULL THEN 1 ELSE 0 END
FROM ' + QUOTENAME(@DesiredDb) + N'.sys.columns AS c
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.tables AS t ON t.object_id = c.object_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.schemas AS s ON s.schema_id = t.schema_id
JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.types AS bt
    ON bt.user_type_id = c.system_type_id AND bt.is_user_defined = 0
LEFT JOIN ' + QUOTENAME(@DesiredDb) + N'.sys.identity_columns AS ic
    ON ic.object_id = c.object_id AND ic.column_id = c.column_id
JOIN #SeedExact AS seed ON seed.sch = s.name AND seed.tbl = t.name
JOIN #NewTable AS n ON n.object_id = t.object_id
WHERE c.is_computed = 0
  AND bt.name NOT IN (N''timestamp'', N''rowversion'')
  AND n.row_count > 0
  AND n.row_count <= @maxRows
  AND NOT EXISTS (SELECT 1 FROM #NeverSeed AS ns WHERE (s.name + N''.'' + t.name) LIKE ns.pattern);';
EXEC sys.sp_executesql @sql, N'@maxRows int', @SeedMaxRows;

DECLARE @col sysname;
DECLARE @type sysname;
DECLARE @expr nvarchar(max);
DECLARE @colList nvarchar(max);
DECLARE @ident bit;
DECLARE @hasIdentity bit;
DECLARE @seedObj int;

IF OBJECT_ID('tempdb..#SeedLine') IS NOT NULL DROP TABLE #SeedLine;
CREATE TABLE #SeedLine (line nvarchar(max) NOT NULL);

DECLARE seedc CURSOR LOCAL FAST_FORWARD FOR
    SELECT DISTINCT object_id, sch, tbl FROM #SeedCol ORDER BY sch, tbl;
OPEN seedc;
FETCH NEXT FROM seedc INTO @seedObj, @sch, @tbl;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF EXISTS (
        SELECT 1 FROM #SeedCol
        WHERE object_id = @seedObj
          AND type_name IN (N'geography', N'geometry', N'hierarchyid', N'sql_variant')
    )
    BEGIN
        INSERT INTO #Overlay (phase, obj_name, warning_text, batch)
        VALUES (
            N'85_seed',
            QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl),
            N'Seed skipped; unsupported column type',
            N'-- Seed skipped for ' + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N' (unsupported column type).'
        );
        FETCH NEXT FROM seedc INTO @seedObj, @sch, @tbl;
        CONTINUE;
    END

    SET @expr = N'';
    SET @colList = N'';
    SET @hasIdentity = 0;

    DECLARE colc CURSOR LOCAL FAST_FORWARD FOR
        SELECT col_name, type_name, is_identity
        FROM #SeedCol
        WHERE object_id = @seedObj
        ORDER BY column_id;
    OPEN colc;
    FETCH NEXT FROM colc INTO @col, @type, @ident;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        IF @colList <> N'' SET @colList = @colList + N', ';
        SET @colList = @colList + QUOTENAME(@col);
        IF @expr <> N'' SET @expr = @expr + N' + N'','' + ';

        IF @type IN (N'int', N'bigint', N'smallint', N'tinyint', N'bit', N'decimal', N'numeric',
                     N'float', N'real', N'money', N'smallmoney')
            SET @expr = @expr + N'ISNULL(CONVERT(nvarchar(100), ' + QUOTENAME(@col) + N'), ' + @q + N'NULL' + @q + N')';
        ELSE IF @type IN (N'binary', N'varbinary', N'image')
            SET @expr = @expr + N'ISNULL(CONVERT(nvarchar(max), ' + QUOTENAME(@col) + N', 1), ' + @q + N'NULL' + @q + N')';
        ELSE IF @type IN (N'date', N'datetime', N'datetime2', N'smalldatetime', N'datetimeoffset', N'time', N'uniqueidentifier')
            SET @expr = @expr + N'ISNULL(' + REPLICATE(@q, 4) + N' + CONVERT(nvarchar(40), ' + QUOTENAME(@col)
                + N', 126) + ' + REPLICATE(@q, 4) + N', ' + @q + N'NULL' + @q + N')';
        ELSE
            SET @expr = @expr
                + N'ISNULL(' + @q + N'N' + REPLICATE(@q, 3)
                + N' + REPLACE(CONVERT(nvarchar(max), ' + QUOTENAME(@col) + N'), '
                + REPLICATE(@q, 4) + N', ' + REPLICATE(@q, 6)
                + N') + ' + REPLICATE(@q, 4) + N', ' + @q + N'NULL' + @q + N')';

        FETCH NEXT FROM colc INTO @col, @type, @ident;
    END
    CLOSE colc;
    DEALLOCATE colc;

    SELECT @hasIdentity = CASE WHEN EXISTS (
        SELECT 1 FROM #SeedCol WHERE object_id = @seedObj AND is_identity = 1
    ) THEN 1 ELSE 0 END;

    TRUNCATE TABLE #SeedLine;

    SET @sql = N'INSERT INTO #SeedLine (line) SELECT N''INSERT INTO '
        + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N' (' + @colList + N') VALUES ('' + '
        + @expr + N' + N'');'' FROM '
        + QUOTENAME(@DesiredDb) + N'.' + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N';';
    EXEC sys.sp_executesql @sql;
    SET @catErr = @@ERROR;
    IF @catErr <> 0
    BEGIN
        RAISERROR('A catalog read failed (%d). No overlay was returned.', 16, 1, @catErr);
        RETURN;
    END

    SET @batch = N'';
    IF @hasIdentity = 1
        SET @batch = N'SET IDENTITY_INSERT ' + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N' ON;' + CHAR(13) + CHAR(10);
    SELECT @batch = @batch + line + CHAR(13) + CHAR(10) FROM #SeedLine;
    IF @hasIdentity = 1
        SET @batch = @batch + N'SET IDENTITY_INSERT ' + QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl) + N' OFF;' + CHAR(13) + CHAR(10);

    INSERT INTO #Overlay (phase, obj_name, batch)
    VALUES (N'85_seed', QUOTENAME(@sch) + N'.' + QUOTENAME(@tbl), @batch);

    FETCH NEXT FROM seedc INTO @seedObj, @sch, @tbl;
END
CLOSE seedc;
DEALLOCATE seedc;

SELECT phase, COUNT(*) AS objects,
       SUM(CASE WHEN warning_text IS NOT NULL THEN 1 ELSE 0 END) AS review_items
FROM #Overlay
GROUP BY phase
ORDER BY MIN(seq);

SELECT seq, phase, obj_name, warning_text
FROM #Overlay
WHERE warning_text IS NOT NULL
ORDER BY seq;

/*
  Write one SQL file per chunk. ADODB.Stream WriteText accepts about 4000
  characters per call, so each write is 3500 characters. An object is never
  split across files. Files contain no GO. #Overlay remains for this SSMS session.
*/
DECLARE @cmd varchar(8000);
DECLARE @stream int;
DECLARE @hr int;
DECLARE @oaSrc nvarchar(255);
DECLARE @oaDesc nvarchar(255);
DECLARE @chunk nvarchar(4000);
DECLARE @pos int;
DECLARE @payLen int;
DECLARE @payload nvarchar(max);
DECLARE @fileChars int;
DECLARE @part int;
DECLARE @outPhase nvarchar(40);
DECLARE @outObj nvarchar(500);
DECLARE @path nvarchar(500);
DECLARE @filePhase nvarchar(40);
DECLARE @filePhaseLast nvarchar(40);
DECLARE @fileObjs int;
DECLARE @dirIs int;

SET @cmd = 'cmd /c if not exist "' + REPLACE(@OutDir, '"', '') + '" mkdir "' + REPLACE(@OutDir, '"', '') + '"';
EXEC xp_cmdshell @cmd, no_output;
SET @cmd = 'cmd /c del /q "' + REPLACE(@OutDir, '"', '') + '\overlay_*.sql" "'
    + REPLACE(@OutDir, '"', '') + '\overlay_000_index.txt" 2>nul';
EXEC xp_cmdshell @cmd, no_output;

DECLARE @fe TABLE (file_exists int, is_dir int, parent_exists int);
INSERT INTO @fe EXEC master.dbo.xp_fileexist @OutDir;
SELECT @dirIs = is_dir FROM @fe;
IF ISNULL(@dirIs, 0) <> 1
BEGIN
    RAISERROR('Could not create output folder %s on %s.', 16, 1, @OutDir, @@SERVERNAME);
    RETURN;
END

IF OBJECT_ID('tempdb..#OutFile') IS NOT NULL DROP TABLE #OutFile;
CREATE TABLE #OutFile (
    part int NOT NULL PRIMARY KEY,
    phase nvarchar(40) NOT NULL,
    obj_count int NOT NULL,
    char_count int NOT NULL,
    file_path nvarchar(500) NOT NULL
);

SET @part = 0;
SET @stream = NULL;
SET @fileChars = 0;
SET @fileObjs = 0;
SET @filePhase = NULL;
SET @path = @OutDir;

DECLARE outc CURSOR LOCAL FAST_FORWARD FOR
    SELECT phase, obj_name, batch FROM #Overlay ORDER BY seq;
OPEN outc;
FETCH NEXT FROM outc INTO @outPhase, @outObj, @batch;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF @stream IS NOT NULL
       AND @fileObjs > 0
       AND (
            @fileChars + (DATALENGTH(ISNULL(@batch, N'')) / 2) + 4 > @MaxFileChars
            OR (@outPhase IN (N'60_key', N'61_index') AND @filePhase NOT IN (N'60_key', N'61_index'))
            OR (@filePhase IN (N'60_key', N'61_index') AND @outPhase NOT IN (N'60_key', N'61_index'))
       )
    BEGIN
        EXEC @hr = sp_OAMethod @stream, 'SaveToFile', NULL, @path, 2;
        IF @hr <> 0
        BEGIN
            SET @oaDesc = NULL;
            EXEC sp_OAGetErrorInfo @stream, @oaSrc OUT, @oaDesc OUT;
            SET @oaDesc = ISNULL(@oaDesc, N'OLE Automation failed');
            EXEC sp_OADestroy @stream;
            CLOSE outc;
            DEALLOCATE outc;
            RAISERROR('Could not write %s. %s', 16, 1, @path, @oaDesc);
            RETURN;
        END
        EXEC sp_OAMethod @stream, 'Close';
        EXEC sp_OADestroy @stream;
        IF @filePhaseLast <> @filePhase
            SET @filePhase = LEFT(@filePhase + N'..' + @filePhaseLast, 40);
        INSERT INTO #OutFile (part, phase, obj_count, char_count, file_path)
        VALUES (@part, @filePhase, @fileObjs, @fileChars, @path);
        SET @stream = NULL;
    END

    IF @stream IS NULL
    BEGIN
        SET @part += 1;
        SET @filePhase = @outPhase;
        SET @filePhaseLast = @outPhase;
        SET @fileObjs = 0;
        SET @fileChars = 0;
        SET @path = @OutDir + N'\overlay_' + RIGHT(N'000' + CONVERT(nvarchar(10), @part), 3) + N'.sql';

        EXEC @hr = sp_OACreate 'ADODB.Stream', @stream OUT;
        IF @hr <> 0 OR @stream IS NULL
        BEGIN
            CLOSE outc;
            DEALLOCATE outc;
            RAISERROR('Could not open a text stream for %s.', 16, 1, @path);
            RETURN;
        END
        EXEC sp_OASetProperty @stream, 'Type', 2;
        EXEC sp_OASetProperty @stream, 'Charset', 'UTF-8';
        EXEC @hr = sp_OAMethod @stream, 'Open';
        IF @hr <> 0
        BEGIN
            SET @oaDesc = NULL;
            EXEC sp_OAGetErrorInfo @stream, @oaSrc OUT, @oaDesc OUT;
            SET @oaDesc = ISNULL(@oaDesc, N'OLE Automation failed');
            EXEC sp_OADestroy @stream;
            CLOSE outc;
            DEALLOCATE outc;
            RAISERROR('Could not open %s. %s', 16, 1, @path, @oaDesc);
            RETURN;
        END

        SET @payload =
            N'/*' + CHAR(13) + CHAR(10)
            + N'  ReMicsDev overlay part ' + CONVERT(nvarchar(10), @part) + CHAR(13) + CHAR(10)
            + N'  Generated ' + CONVERT(nvarchar(19), GETDATE(), 120)
            + N' on ' + @@SERVERNAME + CHAR(13) + CHAR(10)
            + N'  ' + @BaselineDb + N' -> ' + @DesiredDb
            + N'. Apply on ' + @ApplyToDb + N' after the micsprod clone.' + CHAR(13) + CHAR(10)
            + N'  Starts at phase ' + @filePhase + N'. Run the overlay_*.sql files in name order.' + CHAR(13) + CHAR(10)
            + N'  One batch. No GO. RETURN stops this file when the database is wrong.' + CHAR(13) + CHAR(10)
            + N'  QUOTED_IDENTIFIER and the ANSI settings below stay on for filtered indexes.' + CHAR(13) + CHAR(10)
            + N'*/' + CHAR(13) + CHAR(10)
            + N'SET NOEXEC OFF;' + CHAR(13) + CHAR(10)
            + N'SET ANSI_NULLS ON;' + CHAR(13) + CHAR(10)
            + N'SET ANSI_PADDING ON;' + CHAR(13) + CHAR(10)
            + N'SET ANSI_WARNINGS ON;' + CHAR(13) + CHAR(10)
            + N'SET ARITHABORT ON;' + CHAR(13) + CHAR(10)
            + N'SET CONCAT_NULL_YIELDS_NULL ON;' + CHAR(13) + CHAR(10)
            + N'SET NUMERIC_ROUNDABORT OFF;' + CHAR(13) + CHAR(10)
            + N'SET QUOTED_IDENTIFIER ON;' + CHAR(13) + CHAR(10)
            + N'DECLARE @overlayDb sysname;' + CHAR(13) + CHAR(10)
            + N'SET @overlayDb = DB_NAME();' + CHAR(13) + CHAR(10)
            + N'IF @overlayDb <> N''' + REPLACE(@ApplyToDb, @q, @q + @q) + N'''' + CHAR(13) + CHAR(10)
            + N'BEGIN' + CHAR(13) + CHAR(10)
            + N'    RAISERROR(N''Select database ' + REPLACE(@ApplyToDb, @q, @q + @q)
            + N' before running this overlay. Current database is %s.'', 16, 1, @overlayDb);' + CHAR(13) + CHAR(10)
            + N'    RETURN;' + CHAR(13) + CHAR(10)
            + N'END' + CHAR(13) + CHAR(10) + CHAR(13) + CHAR(10);

        SET @pos = 1;
        SET @payLen = DATALENGTH(@payload) / 2;
        WHILE @pos <= @payLen
        BEGIN
            SET @chunk = SUBSTRING(@payload, @pos, 3500);
            EXEC @hr = sp_OAMethod @stream, 'WriteText', NULL, @chunk;
            IF @hr <> 0
            BEGIN
                SET @oaDesc = NULL;
                EXEC sp_OAGetErrorInfo @stream, @oaSrc OUT, @oaDesc OUT;
            SET @oaDesc = ISNULL(@oaDesc, N'OLE Automation failed');
                EXEC sp_OADestroy @stream;
                CLOSE outc;
                DEALLOCATE outc;
                RAISERROR('Could not write %s. %s', 16, 1, @path, @oaDesc);
                RETURN;
            END
            SET @pos += 3500;
        END
        SET @fileChars = @payLen;
    END

    SET @payload = ISNULL(@batch, N'') + CHAR(13) + CHAR(10) + CHAR(13) + CHAR(10);
    SET @pos = 1;
    SET @payLen = DATALENGTH(@payload) / 2;
    WHILE @pos <= @payLen
    BEGIN
        SET @chunk = SUBSTRING(@payload, @pos, 3500);
        EXEC @hr = sp_OAMethod @stream, 'WriteText', NULL, @chunk;
        IF @hr <> 0
        BEGIN
            SET @oaDesc = NULL;
            EXEC sp_OAGetErrorInfo @stream, @oaSrc OUT, @oaDesc OUT;
            SET @oaDesc = ISNULL(@oaDesc, N'OLE Automation failed');
            EXEC sp_OADestroy @stream;
            CLOSE outc;
            DEALLOCATE outc;
            RAISERROR('Could not write %s. %s', 16, 1, @path, @oaDesc);
            RETURN;
        END
        SET @pos += 3500;
    END
    SET @fileChars += @payLen;
    SET @fileObjs += 1;
    SET @filePhaseLast = @outPhase;

    FETCH NEXT FROM outc INTO @outPhase, @outObj, @batch;
END
CLOSE outc;
DEALLOCATE outc;

IF @stream IS NOT NULL
BEGIN
    EXEC @hr = sp_OAMethod @stream, 'SaveToFile', NULL, @path, 2;
    IF @hr <> 0
    BEGIN
        SET @oaDesc = NULL;
        EXEC sp_OAGetErrorInfo @stream, @oaSrc OUT, @oaDesc OUT;
            SET @oaDesc = ISNULL(@oaDesc, N'OLE Automation failed');
        EXEC sp_OADestroy @stream;
        RAISERROR('Could not write %s. %s', 16, 1, @path, @oaDesc);
        RETURN;
    END
    EXEC sp_OAMethod @stream, 'Close';
    EXEC sp_OADestroy @stream;
    SET @stream = NULL;
    IF @filePhaseLast <> @filePhase
        SET @filePhase = LEFT(@filePhase + N'..' + @filePhaseLast, 40);
    INSERT INTO #OutFile (part, phase, obj_count, char_count, file_path)
    VALUES (@part, @filePhase, @fileObjs, @fileChars, @path);
END

SET @payload =
    N'ReMicsDev overlay' + CHAR(13) + CHAR(10)
    + N'Generated ' + CONVERT(nvarchar(19), GETDATE(), 120) + N' on ' + @@SERVERNAME + CHAR(13) + CHAR(10)
    + @BaselineDb + N' -> ' + @DesiredDb + N'. Apply on ' + @ApplyToDb
    + N' after the micsprod clone.' + CHAR(13) + CHAR(10)
    + N'Run the .sql files in this order. Each file is one batch and returns when the database is not ' + @ApplyToDb + N'.' + CHAR(13) + CHAR(10)
    + CHAR(13) + CHAR(10);
DECLARE idxc CURSOR LOCAL FAST_FORWARD FOR
    SELECT phase, obj_count, char_count, file_path, part FROM #OutFile ORDER BY part;
OPEN idxc;
FETCH NEXT FROM idxc INTO @outPhase, @fileObjs, @fileChars, @path, @part;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @payload = @payload
        + RIGHT(N'000' + CONVERT(nvarchar(10), @part), 3)
        + N'  ' + @outPhase
        + N'  ' + CONVERT(nvarchar(10), @fileObjs) + N' objects'
        + N'  ' + CONVERT(nvarchar(10), @fileChars) + N' chars'
        + CHAR(13) + CHAR(10)
        + N'     ' + @path + CHAR(13) + CHAR(10);
    FETCH NEXT FROM idxc INTO @outPhase, @fileObjs, @fileChars, @path, @part;
END
CLOSE idxc;
DEALLOCATE idxc;

SET @path = @OutDir + N'\overlay_000_index.txt';
EXEC @hr = sp_OACreate 'ADODB.Stream', @stream OUT;
IF @hr = 0 AND @stream IS NOT NULL
BEGIN
    EXEC sp_OASetProperty @stream, 'Type', 2;
    EXEC sp_OASetProperty @stream, 'Charset', 'UTF-8';
    EXEC @hr = sp_OAMethod @stream, 'Open';
END
IF @hr <> 0 OR @stream IS NULL
BEGIN
    RAISERROR('Could not write %s.', 16, 1, @path);
    RETURN;
END
SET @pos = 1;
SET @payLen = DATALENGTH(@payload) / 2;
WHILE @pos <= @payLen
BEGIN
    SET @chunk = SUBSTRING(@payload, @pos, 3500);
    EXEC @hr = sp_OAMethod @stream, 'WriteText', NULL, @chunk;
    IF @hr <> 0
    BEGIN
        SET @oaDesc = NULL;
        EXEC sp_OAGetErrorInfo @stream, @oaSrc OUT, @oaDesc OUT;
            SET @oaDesc = ISNULL(@oaDesc, N'OLE Automation failed');
        EXEC sp_OADestroy @stream;
        RAISERROR('Could not write %s. %s', 16, 1, @path, @oaDesc);
        RETURN;
    END
    SET @pos += 3500;
END
EXEC @hr = sp_OAMethod @stream, 'SaveToFile', NULL, @path, 2;
EXEC sp_OAMethod @stream, 'Close';
EXEC sp_OADestroy @stream;
IF @hr <> 0
BEGIN
    RAISERROR('Could not write %s.', 16, 1, @path);
    RETURN;
END

SELECT
    part,
    phase,
    obj_count,
    char_count,
    file_path,
    CASE
        WHEN file_path LIKE N'[A-Za-z]:\%' THEN
            N'\\' + CONVERT(nvarchar(128), SERVERPROPERTY('MachineName'))
            + N'\' + UPPER(LEFT(file_path, 1)) + N'$' + SUBSTRING(file_path, 3, 500)
        ELSE NULL
    END AS unc_path
FROM #OutFile
ORDER BY part;
