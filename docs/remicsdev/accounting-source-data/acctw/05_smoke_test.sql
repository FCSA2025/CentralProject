-- Smoke test: harvest whatever is in web.daily_usage, nightly for available dates, month-close Sep 2026.
SET NOCOUNT ON;

PRINT '=== 1) Harvest ===';
EXEC acctw.HarvestDailyUsage;

PRINT '=== 2) Fact counts ===';
SELECT 'session_fact' t, COUNT(*) n, MIN(session_end) mind, MAX(session_end) maxd FROM acctw.session_fact
UNION ALL
SELECT 'job_cpu_fact', COUNT(*), MIN(ended_at), MAX(ended_at) FROM acctw.job_cpu_fact;

PRINT '=== 3) Nightly for dates with source data ===';
-- fees: Sep 30 / Oct 1; db storage Jul-Oct; disk fileStorage_temp often only latest day
DECLARE @d date;

DECLARE dcur CURSOR LOCAL FAST_FORWARD FOR
SELECT DISTINCT d
FROM (
    SELECT storage_date AS d FROM acct.daily_storage WHERE storage_date BETWEEN '2026-09-01' AND '2026-10-02'
    UNION
    SELECT date FROM dbo.t_feecalalltot WHERE date BETWEEN '2026-09-01' AND '2026-10-02'
    UNION
    SELECT storage_date FROM acct.fileStorage_temp WHERE storage_date BETWEEN '2026-09-01' AND '2026-10-02'
) x
ORDER BY d;

OPEN dcur;
FETCH NEXT FROM dcur INTO @d;
WHILE @@FETCH_STATUS = 0
BEGIN
    PRINT CONCAT('Nightly ', CONVERT(char(10), @d, 120));
    EXEC acctw.NightlySnapshots @as_of_date = @d;
    FETCH NEXT FROM dcur INTO @d;
END
CLOSE dcur;
DEALLOCATE dcur;

PRINT '=== 4) Month close Sep 2026 ===';
EXEC acctw.MonthClose @billing_year = 2026, @billing_month = 9;

PRINT '=== 5) Sample USWR view ===';
SELECT TOP 15 operator, mdbstorage_kb, opera_kb, disk_kb, private_storage_kb,
       webconnect_hours, process_time_minutes, tsip_runs, login_count
FROM acctw.v_uswr_mtd
WHERE billing_year = 2026 AND billing_month = 9
ORDER BY ISNULL(mdbstorage_kb, 0) DESC;

PRINT '=== 6) Sample fee view ===';
SELECT TOP 10 operator, fee_alltot_avg, fee_xreplace_avg
FROM acctw.v_feecal_month
WHERE billing_year = 2026 AND billing_month = 9
ORDER BY ISNULL(fee_alltot_avg, 0) DESC;

PRINT '=== 7) Job run log ===';
SELECT TOP 20 job_run_id, job_name, as_of_date, status, row_count, started_at, ended_at, error_text
FROM acctw.job_run
ORDER BY job_run_id DESC;

PRINT '=== 8) Harvest state ===';
SELECT * FROM acctw.harvest_state;

PRINT 'SMOKE COMPLETE';
GO
