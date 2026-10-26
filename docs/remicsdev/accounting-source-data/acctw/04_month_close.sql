-- Month-close: publish metric_monthly from daily tables (overwrite year/month).
-- SQL Server 2014 compatible (DROP + CREATE, not CREATE OR ALTER).
-- Database: micsprod
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'acctw.MonthClose', N'P') IS NOT NULL
    DROP PROCEDURE acctw.MonthClose;
GO

CREATE PROCEDURE acctw.MonthClose
    @billing_year  int,
    @billing_month int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @billing_month < 1 OR @billing_month > 12
        THROW 50001, 'billing_month must be 1-12', 1;

    DECLARE @started datetime = GETDATE();
    DECLARE @strt date = DATEFROMPARTS(@billing_year, @billing_month, 1);
    DECLARE @endp date = EOMONTH(@strt);
    DECLARE @eom date = @endp;
    DECLARE @rows int = 0;
    DECLARE @err varchar(1000);
    DECLARE @job_id bigint;

    BEGIN TRY
        INSERT INTO acctw.job_run (job_name, as_of_date, status, started_at)
        VALUES (N'month_close', @endp, N'ok', @started);
        SET @job_id = SCOPE_IDENTITY();

        -- Prefer true EOM snapshot; if missing, use latest day in month that exists.
        IF NOT EXISTS (SELECT 1 FROM acctw.db_storage_daily WHERE as_of_date = @eom)
            SELECT @eom = MAX(as_of_date)
            FROM acctw.db_storage_daily
            WHERE as_of_date BETWEEN @strt AND @endp;

        DELETE FROM acctw.metric_monthly
        WHERE billing_year = @billing_year AND billing_month = @billing_month;

        /* connect / logins */
        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'connect_seconds',
               SUM(connect_seconds), N'seconds'
        FROM acctw.usage_daily
        WHERE as_of_date BETWEEN @strt AND @endp
          AND function_code = N'WEB_CONN'
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'login_count',
               SUM(event_count), N'count'
        FROM acctw.usage_daily
        WHERE as_of_date BETWEEN @strt AND @endp
          AND function_code = N'WEB_CONN'
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        /* TSIP */
        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'tsip_cpu_ms',
               SUM(total_cpu_ms), N'ms'
        FROM acctw.usage_daily
        WHERE as_of_date BETWEEN @strt AND @endp
          AND function_code = N'TPRUNTSIP'
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'tsip_run_count',
               SUM(event_count), N'count'
        FROM acctw.usage_daily
        WHERE as_of_date BETWEEN @strt AND @endp
          AND function_code = N'TPRUNTSIP'
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        /* all CPU (non-session) */
        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'all_cpu_ms',
               SUM(total_cpu_ms), N'ms'
        FROM acctw.usage_daily
        WHERE as_of_date BETWEEN @strt AND @endp
          AND function_code <> N'WEB_CONN'
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        /* storage EOM / latest */
        IF @eom IS NOT NULL
        BEGIN
            INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
            SELECT @billing_year, @billing_month, operator, N'mdb_bytes_eom', mdb_bytes, N'bytes'
            FROM acctw.db_storage_daily WHERE as_of_date = @eom;
            SET @rows += @@ROWCOUNT;

            INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
            SELECT @billing_year, @billing_month, operator, N'opera_bytes_eom', opera_bytes, N'bytes'
            FROM acctw.db_storage_daily WHERE as_of_date = @eom;
            SET @rows += @@ROWCOUNT;
        END

        DECLARE @disk_eom date =
            (SELECT MAX(as_of_date) FROM acctw.disk_storage_daily
             WHERE as_of_date BETWEEN @strt AND @endp);

        IF @disk_eom IS NOT NULL
        BEGIN
            INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
            SELECT @billing_year, @billing_month, operator, N'disk_bytes_eom', disk_bytes, N'bytes'
            FROM acctw.disk_storage_daily WHERE as_of_date = @disk_eom;
            SET @rows += @@ROWCOUNT;
        END

        /* fee month averages */
        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'fee_alltot_avg',
               AVG(total_fee), N'fee_units'
        FROM acctw.fee_alltot_daily
        WHERE as_of_date BETWEEN @strt AND @endp
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        INSERT INTO acctw.metric_monthly (billing_year, billing_month, operator, metric_code, metric_value, unit)
        SELECT @billing_year, @billing_month, operator, N'fee_xreplace_avg',
               AVG(total_fee), N'fee_units'
        FROM acctw.fee_xreplace_daily
        WHERE as_of_date BETWEEN @strt AND @endp
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        UPDATE acctw.job_run
        SET row_count = @rows, ended_at = GETDATE(), status = N'ok'
        WHERE job_run_id = @job_id;

        SELECT @billing_year AS billing_year, @billing_month AS billing_month,
               @eom AS storage_as_of, @disk_eom AS disk_as_of, @rows AS metric_rows;
    END TRY
    BEGIN CATCH
        SET @err = LEFT(ERROR_MESSAGE(), 1000);
        IF @job_id IS NOT NULL
            UPDATE acctw.job_run
            SET status = N'fail', ended_at = GETDATE(), error_text = @err
            WHERE job_run_id = @job_id;
        ELSE
            INSERT INTO acctw.job_run (job_name, as_of_date, status, started_at, ended_at, error_text)
            VALUES (N'month_close', @endp, N'fail', @started, GETDATE(), @err);
        THROW;
    END CATCH
END
GO

/* ---------- report views (SQL 2014: DROP + CREATE) ---------- */

IF OBJECT_ID(N'acctw.v_uswr_mtd', N'V') IS NOT NULL
    DROP VIEW acctw.v_uswr_mtd;
GO
CREATE VIEW acctw.v_uswr_mtd
AS
SELECT
    m.billing_year,
    m.billing_month,
    m.operator,
    MAX(CASE WHEN m.metric_code = N'mdb_bytes_eom' THEN m.metric_value / 1024.0 END) AS mdbstorage_kb,
    MAX(CASE WHEN m.metric_code = N'opera_bytes_eom' THEN m.metric_value / 1024.0 END) AS opera_kb,
    MAX(CASE WHEN m.metric_code = N'disk_bytes_eom' THEN m.metric_value / 1024.0 END) AS disk_kb,
    MAX(CASE WHEN m.metric_code = N'connect_seconds' THEN m.metric_value / 3600.0 END) AS webconnect_hours,
    MAX(CASE WHEN m.metric_code = N'all_cpu_ms' THEN m.metric_value / 60000.0 END) AS process_time_minutes,
    MAX(CASE WHEN m.metric_code = N'tsip_cpu_ms' THEN m.metric_value / 60000.0 END) AS tsip_cpu_minutes,
    MAX(CASE WHEN m.metric_code = N'tsip_run_count' THEN m.metric_value END) AS tsip_runs,
    MAX(CASE WHEN m.metric_code = N'login_count' THEN m.metric_value END) AS login_count,
    /* private_storage USWR style: (disk + opera) / 1024 when both present */
    (ISNULL(MAX(CASE WHEN m.metric_code = N'disk_bytes_eom' THEN m.metric_value END), 0)
   + ISNULL(MAX(CASE WHEN m.metric_code = N'opera_bytes_eom' THEN m.metric_value END), 0)) / 1024.0 AS private_storage_kb
FROM acctw.metric_monthly m
GROUP BY m.billing_year, m.billing_month, m.operator;
GO

IF OBJECT_ID(N'acctw.v_feecal_month', N'V') IS NOT NULL
    DROP VIEW acctw.v_feecal_month;
GO
CREATE VIEW acctw.v_feecal_month
AS
SELECT
    billing_year,
    billing_month,
    operator,
    MAX(CASE WHEN metric_code = N'fee_alltot_avg' THEN metric_value END) AS fee_alltot_avg,
    MAX(CASE WHEN metric_code = N'fee_xreplace_avg' THEN metric_value END) AS fee_xreplace_avg
FROM acctw.metric_monthly
WHERE metric_code IN (N'fee_alltot_avg', N'fee_xreplace_avg')
GROUP BY billing_year, billing_month, operator;
GO

IF OBJECT_ID(N'acctw.v_members_usage_month', N'V') IS NOT NULL
    DROP VIEW acctw.v_members_usage_month;
GO
CREATE VIEW acctw.v_members_usage_month
AS
SELECT
    billing_year,
    billing_month,
    operator,
    MAX(CASE WHEN metric_code = N'connect_seconds' THEN metric_value / 3600.0 END) AS connect_hours,
    MAX(CASE WHEN metric_code = N'tsip_run_count' THEN metric_value END) AS tsip_runs,
    MAX(CASE WHEN metric_code = N'all_cpu_ms' THEN metric_value / 60000.0 END) AS cpu_minutes,
    MAX(CASE WHEN metric_code = N'tsip_cpu_ms' THEN metric_value / 60000.0 END) AS tsip_cpu_minutes,
    MAX(CASE WHEN metric_code = N'login_count' THEN metric_value END) AS login_count
FROM acctw.metric_monthly
GROUP BY billing_year, billing_month, operator;
GO

PRINT 'acctw.MonthClose + views created';
GO
