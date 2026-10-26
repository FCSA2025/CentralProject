-- Nightly idempotent snapshots for a single as_of_date.
-- Reads classic temps / daily fee tables; does not modify classic tables.
-- SQL Server 2014 compatible (DROP + CREATE, not CREATE OR ALTER).
-- Database: micsprod
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'acctw.NightlySnapshots', N'P') IS NOT NULL
    DROP PROCEDURE acctw.NightlySnapshots;
GO

CREATE PROCEDURE acctw.NightlySnapshots
    @as_of_date date = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @as_of_date IS NULL
        SET @as_of_date = DATEADD(day, -1, CAST(GETDATE() AS date));

    DECLARE @started datetime = GETDATE();
    DECLARE @rows int = 0;
    DECLARE @err varchar(1000);
    DECLARE @job_id bigint;

    BEGIN TRY
        INSERT INTO acctw.job_run (job_name, as_of_date, status, started_at)
        VALUES (N'nightly_snapshots', @as_of_date, N'ok', @started);
        SET @job_id = SCOPE_IDENTITY();

        /* ---- disk file fact + disk_storage_daily from acct.fileStorage_temp ---- */
        DELETE FROM acctw.disk_file_fact WHERE as_of_date = @as_of_date;
        INSERT INTO acctw.disk_file_fact (as_of_date, operator, micsid, rel_path, bytes, project_code)
        SELECT
            storage_date,
            RTRIM(operator),
            RTRIM(micsid),
            LEFT(ISNULL(file_name, ''), 260),
            CAST(ISNULL(total_space, 0) AS bigint),
            NULLIF(RTRIM(ISNULL(project_code, '')), '')
        FROM acct.fileStorage_temp
        WHERE storage_date = @as_of_date
          AND operator IS NOT NULL
          AND RTRIM(operator) <> '';
        SET @rows += @@ROWCOUNT;

        DELETE FROM acctw.disk_storage_daily WHERE as_of_date = @as_of_date;
        INSERT INTO acctw.disk_storage_daily (as_of_date, operator, disk_bytes, file_count)
        SELECT as_of_date, operator, SUM(bytes), COUNT(*)
        FROM acctw.disk_file_fact
        WHERE as_of_date = @as_of_date
        GROUP BY as_of_date, operator;
        SET @rows += @@ROWCOUNT;

        /* ---- db_storage_daily from acct.daily_storage (already operator rollup rows) ---- */
        DELETE FROM acctw.db_storage_daily WHERE as_of_date = @as_of_date;
        INSERT INTO acctw.db_storage_daily (as_of_date, operator, mdb_bytes, opera_bytes)
        SELECT
            storage_date,
            RTRIM(operator),
            CAST(SUM(ISNULL(mdbstorage, 0)) AS bigint),
            CAST(SUM(ISNULL(operastorage, 0)) AS bigint)
        FROM acct.daily_storage
        WHERE storage_date = @as_of_date
          AND operator IS NOT NULL
          AND RTRIM(operator) <> ''
        GROUP BY storage_date, RTRIM(operator);
        SET @rows += @@ROWCOUNT;

        /* ---- fee alltot from dbo.t_feecalalltot ---- */
        DELETE FROM acctw.fee_alltot_daily WHERE as_of_date = @as_of_date;
        INSERT INTO acctw.fee_alltot_daily (as_of_date, operator, admin_name, ts_fee, es_fee)
        SELECT
            date,
            RTRIM(oper),
            NULLIF(RTRIM(ISNULL(admin, '')), ''),
            CAST(ISNULL(tstot, 0) AS float),
            CAST(ISNULL(estot, 0) AS float)
        FROM dbo.t_feecalalltot
        WHERE date = @as_of_date
          AND oper IS NOT NULL
          AND RTRIM(oper) <> '';
        SET @rows += @@ROWCOUNT;

        /* ---- fee xreplace from dbo.t_feecalxreplace ---- */
        DELETE FROM acctw.fee_xreplace_daily WHERE as_of_date = @as_of_date;
        INSERT INTO acctw.fee_xreplace_daily (as_of_date, operator, admin_name, tx_fee, rx_fee)
        SELECT
            date,
            RTRIM(oper),
            NULLIF(RTRIM(ISNULL(admin, '')), ''),
            CAST(ISNULL(txfee, 0) AS float),
            CAST(ISNULL(rxfee, 0) AS float)
        FROM dbo.t_feecalxreplace
        WHERE date = @as_of_date
          AND oper IS NOT NULL
          AND RTRIM(oper) <> '';
        SET @rows += @@ROWCOUNT;

        /* ---- usage_daily from harvested facts ---- */
        DELETE FROM acctw.usage_daily WHERE as_of_date = @as_of_date;

        INSERT INTO acctw.usage_daily
            (as_of_date, operator, function_code, event_count, connect_seconds, user_cpu_ms, total_cpu_ms)
        SELECT
            @as_of_date,
            operator,
            N'WEB_CONN',
            COUNT(*),
            SUM(CAST(connect_seconds AS bigint)),
            0,
            0
        FROM acctw.session_fact
        WHERE CAST(session_end AS date) = @as_of_date
        GROUP BY operator;
        SET @rows += @@ROWCOUNT;

        INSERT INTO acctw.usage_daily
            (as_of_date, operator, function_code, event_count, connect_seconds, user_cpu_ms, total_cpu_ms)
        SELECT
            @as_of_date,
            operator,
            function_code,
            COUNT(*),
            SUM(CAST(wall_seconds AS bigint)),
            SUM(CAST(user_cpu_ms AS bigint)),
            SUM(CAST(total_cpu_ms AS bigint))
        FROM acctw.job_cpu_fact
        WHERE CAST(ended_at AS date) = @as_of_date
        GROUP BY operator, function_code;
        SET @rows += @@ROWCOUNT;

        UPDATE acctw.job_run
        SET row_count = @rows, ended_at = GETDATE(), status = N'ok'
        WHERE job_run_id = @job_id;

        SELECT @as_of_date AS as_of_date, @rows AS rows_touched;
    END TRY
    BEGIN CATCH
        SET @err = LEFT(ERROR_MESSAGE(), 1000);
        IF @job_id IS NOT NULL
            UPDATE acctw.job_run
            SET status = N'fail', ended_at = GETDATE(), error_text = @err
            WHERE job_run_id = @job_id;
        ELSE
            INSERT INTO acctw.job_run (job_name, as_of_date, status, started_at, ended_at, error_text)
            VALUES (N'nightly_snapshots', @as_of_date, N'fail', @started, GETDATE(), @err);
        THROW;
    END CATCH
END
GO

PRINT 'acctw.NightlySnapshots created';
GO
