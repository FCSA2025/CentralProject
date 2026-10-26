-- Harvest web.daily_usage into long-lived acctw facts (no C#).
-- Schedule every 15-60 minutes via SQL Agent. Idempotent via unique indexes.
-- SQL Server 2014 compatible (DROP + CREATE, not CREATE OR ALTER).
-- Database: micsprod
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'acctw.HarvestDailyUsage', N'P') IS NOT NULL
    DROP PROCEDURE acctw.HarvestDailyUsage;
GO

CREATE PROCEDURE acctw.HarvestDailyUsage
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @started datetime = GETDATE();
    DECLARE @wm datetime;
    DECLARE @new_wm datetime;
    DECLARE @sess int = 0;
    DECLARE @jobs int = 0;
    DECLARE @err varchar(1000);

    BEGIN TRY
        SELECT @wm = ISNULL(watermark_dt, '1900-01-01')
        FROM acctw.harvest_state
        WHERE state_key = N'daily_usage';

        IF @wm IS NULL
        BEGIN
            INSERT INTO acctw.harvest_state (state_key, watermark_dt, last_row_count)
            VALUES (N'daily_usage', '1900-01-01', 0);
            SET @wm = '1900-01-01';
        END

        -- Overlap window: re-read last 2 hours so late-arriving / clock-skew rows are not missed.
        -- Unique indexes prevent duplicates.
        DECLARE @from datetime = DATEADD(hour, -2, @wm);

        ;WITH src AS (
            SELECT
                RTRIM(operator) AS operator,
                RTRIM(micsid) AS micsid,
                create_date,
                RTRIM(ISNULL(project_code, '')) AS project_code,
                RTRIM(mics_function) AS function_code,
                ISNULL(connect_time, 0) AS connect_time,
                ISNULL(user_cputime, 0) AS user_cputime,
                ISNULL(total_cputime, 0) AS total_cputime,
                RTRIM(ISNULL(info, '')) AS source_info
            FROM web.daily_usage
            WHERE create_date >= @from
              AND operator IS NOT NULL
              AND RTRIM(operator) <> ''
        )
        INSERT INTO acctw.session_fact (operator, micsid, session_end, connect_seconds, project_code, source_info)
        SELECT s.operator, s.micsid, s.create_date, s.connect_time, NULLIF(s.project_code, ''), NULLIF(s.source_info, '')
        FROM src s
        WHERE s.function_code = N'WEB_CONN'
          AND NOT EXISTS (
              SELECT 1
              FROM acctw.session_fact f
              WHERE f.operator = s.operator
                AND f.micsid = s.micsid
                AND f.session_end = s.create_date
                AND f.connect_seconds = s.connect_time
                AND ISNULL(f.project_code, '') = s.project_code
          );
        SET @sess = @@ROWCOUNT;

        ;WITH src AS (
            SELECT
                RTRIM(operator) AS operator,
                RTRIM(micsid) AS micsid,
                create_date,
                RTRIM(ISNULL(project_code, '')) AS project_code,
                RTRIM(mics_function) AS function_code,
                ISNULL(connect_time, 0) AS connect_time,
                ISNULL(user_cputime, 0) AS user_cputime,
                ISNULL(total_cputime, 0) AS total_cputime,
                RTRIM(ISNULL(info, '')) AS source_info
            FROM web.daily_usage
            WHERE create_date >= @from
              AND operator IS NOT NULL
              AND RTRIM(operator) <> ''
              AND RTRIM(mics_function) <> N'WEB_CONN'
        )
        INSERT INTO acctw.job_cpu_fact
            (operator, micsid, function_code, ended_at, wall_seconds, user_cpu_ms, total_cpu_ms, project_code, source_info)
        SELECT s.operator, s.micsid, s.function_code, s.create_date,
               s.connect_time, s.user_cputime, s.total_cputime,
               NULLIF(s.project_code, ''), NULLIF(s.source_info, '')
        FROM src s
        WHERE NOT EXISTS (
              SELECT 1
              FROM acctw.job_cpu_fact f
              WHERE f.operator = s.operator
                AND f.micsid = s.micsid
                AND f.function_code = s.function_code
                AND f.ended_at = s.create_date
                AND f.wall_seconds = s.connect_time
                AND f.total_cpu_ms = s.total_cputime
                AND ISNULL(f.project_code, '') = s.project_code
          );
        SET @jobs = @@ROWCOUNT;

        SELECT @new_wm = MAX(create_date) FROM web.daily_usage;
        IF @new_wm IS NULL SET @new_wm = @wm;
        IF @new_wm < @wm SET @new_wm = @wm;

        UPDATE acctw.harvest_state
        SET watermark_dt = @new_wm,
            last_row_count = @sess + @jobs,
            updated_at = GETDATE()
        WHERE state_key = N'daily_usage';

        INSERT INTO acctw.job_run (job_name, as_of_date, status, row_count, started_at, ended_at)
        VALUES (N'harvest_daily_usage', CAST(GETDATE() AS date), N'ok', @sess + @jobs, @started, GETDATE());

        SELECT @sess AS session_rows_inserted, @jobs AS job_rows_inserted, @new_wm AS watermark_dt;
    END TRY
    BEGIN CATCH
        SET @err = LEFT(ERROR_MESSAGE(), 1000);
        INSERT INTO acctw.job_run (job_name, as_of_date, status, row_count, started_at, ended_at, error_text)
        VALUES (N'harvest_daily_usage', CAST(GETDATE() AS date), N'fail', NULL, @started, GETDATE(), @err);
        THROW;
    END CATCH
END
GO

PRINT 'acctw.HarvestDailyUsage created';
GO
