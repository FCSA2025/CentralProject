-- ISED / TAFL table inventory across online databases
-- Instance: EC2AMAZ-9DKDM82\REMICS_DEV (adjust as needed)
-- Usage:
--   sqlcmd -S "EC2AMAZ-9DKDM82\REMICS_DEV" -E -W -i inventory-query.sql -o ised-catalog-out.txt

SET NOCOUNT ON;

CREATE TABLE #t (
  db   sysname,
  sch  sysname,
  tbl  sysname,
  rows bigint
);

DECLARE @db sysname, @q nvarchar(max);

DECLARE c CURSOR LOCAL FAST_FORWARD FOR
  SELECT name
  FROM sys.databases
  WHERE state_desc = 'ONLINE'
    AND name NOT IN ('tempdb', 'model', 'msdb')
    AND HAS_DBACCESS(name) = 1;

OPEN c;
FETCH NEXT FROM c INTO @db;

WHILE @@FETCH_STATUS = 0
BEGIN
  SET @q = N'
    INSERT #t
    SELECT N''' + @db + N''', s.name, t.name, SUM(p.rows)
    FROM ' + QUOTENAME(@db) + N'.sys.tables t
    JOIN ' + QUOTENAME(@db) + N'.sys.schemas s ON s.schema_id = t.schema_id
    JOIN ' + QUOTENAME(@db) + N'.sys.partitions p
      ON p.object_id = t.object_id AND p.index_id IN (0, 1)
    WHERE t.name LIKE ''%ISED%''
       OR t.name LIKE ''%Ised%''
       OR t.name LIKE ''%Tafl%''
       OR t.name LIKE ''%TAFL%''
       OR t.name LIKE ''%LicenseeName%''
    GROUP BY s.name, t.name;';

  BEGIN TRY
    EXEC (@q);
  END TRY
  BEGIN CATCH
    PRINT @db + N': ' + ERROR_MESSAGE();
  END CATCH;

  FETCH NEXT FROM c INTO @db;
END;

CLOSE c;
DEALLOCATE c;

SELECT db, sch, tbl, rows
FROM #t
ORDER BY db,
  CASE
    WHEN tbl LIKE 'IsedTafl%' OR tbl LIKE 'ISEDTafl%' THEN 0
    WHEN tbl LIKE 'ISEDCleaned%' THEN 1
    WHEN tbl LIKE 'ISEDMerged%' THEN 2
    WHEN tbl LIKE 'ISEDIntermediate%' THEN 3
    WHEN tbl LIKE 'ft_ised%' OR tbl LIKE 'fe_ised%' THEN 4
    ELSE 5
  END,
  sch,
  tbl;

DROP TABLE #t;
