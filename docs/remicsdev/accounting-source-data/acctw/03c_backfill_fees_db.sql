-- One-shot catch-up: copy fee + DB snapshots into acctw for dates that
-- classic tables have but acctw is missing.
-- Uses acctw.NightlyFeesDb only (insert-only). Does NOT call NightlySnapshots.
-- Safe to re-run. Apply on prod: sqlcmd -I -d micsprod -i 03c_backfill_fees_db.sql
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

DECLARE @d date;
DECLARE @end date;

SELECT @end = MAX(v)
FROM (
    SELECT MAX(date) AS v FROM dbo.t_feecalalltot
    UNION ALL
    SELECT MAX(date) FROM foad.feecalalltot
    UNION ALL
    SELECT MAX(date) FROM dbo.t_feecalxreplace
    UNION ALL
    SELECT MAX(storage_date) FROM acct.daily_storage
) x;

-- First date after the Oct 5 smoke backfill (acctw fees/DB stop at 2026-10-02).
SET @d = '2026-10-03';

IF @end IS NULL
BEGIN
    PRINT 'No classic fee/storage dates found; nothing to backfill.';
    RETURN;
END

PRINT CONCAT('Backfill NightlyFeesDb ', CONVERT(char(10), @d, 120), ' through ', CONVERT(char(10), @end, 120));

WHILE @d <= @end
BEGIN
    PRINT CONCAT('NightlyFeesDb ', CONVERT(char(10), @d, 120));
    EXEC acctw.NightlyFeesDb @as_of_date = @d;
    SET @d = DATEADD(day, 1, @d);
END

PRINT '=== acctw fee/DB date coverage after backfill ===';
SELECT 'fee_alltot_daily' t, MIN(as_of_date) dmin, MAX(as_of_date) dmax, COUNT(*) n FROM acctw.fee_alltot_daily
UNION ALL
SELECT 'fee_xreplace_daily', MIN(as_of_date), MAX(as_of_date), COUNT(*) FROM acctw.fee_xreplace_daily
UNION ALL
SELECT 'db_storage_daily', MIN(as_of_date), MAX(as_of_date), COUNT(*) FROM acctw.db_storage_daily;
GO
