-- Create SQL Agent jobs for acctw.
-- Database: micsprod | SQL Server 2014 compatible
-- Requires SQL Agent service running. Does not touch classic DailyBilling jobs.
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

USE msdb;
GO

/* ---- helper: drop job if exists ---- */
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'acctw_HarvestDailyUsage')
    EXEC msdb.dbo.sp_delete_job @job_name = N'acctw_HarvestDailyUsage', @delete_unused_schedule = 1;
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'acctw_NightlySnapshots')
    EXEC msdb.dbo.sp_delete_job @job_name = N'acctw_NightlySnapshots', @delete_unused_schedule = 1;
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'acctw_MonthClose')
    EXEC msdb.dbo.sp_delete_job @job_name = N'acctw_MonthClose', @delete_unused_schedule = 1;
GO

/* ========== 1) Harvest every 30 minutes ========== */
DECLARE @jobId uniqueidentifier;

EXEC msdb.dbo.sp_add_job
    @job_name = N'acctw_HarvestDailyUsage',
    @enabled = 1,
    @description = N'Copy web.daily_usage into acctw.session_fact / job_cpu_fact (idempotent).',
    @job_id = @jobId OUTPUT;

EXEC msdb.dbo.sp_add_jobstep
    @job_id = @jobId,
    @step_name = N'Harvest',
    @subsystem = N'TSQL',
    @database_name = N'micsprod',
    @command = N'EXEC acctw.HarvestDailyUsage;',
    @on_success_action = 1,
    @on_fail_action = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = N'acctw_Harvest_Every30Min',
    @enabled = 1,
    @freq_type = 4,              -- daily
    @freq_interval = 1,
    @freq_subday_type = 4,       -- minutes
    @freq_subday_interval = 30,
    @active_start_time = 0;

EXEC msdb.dbo.sp_attach_schedule
    @job_id = @jobId,
    @schedule_name = N'acctw_Harvest_Every30Min';

EXEC msdb.dbo.sp_add_jobserver @job_id = @jobId, @server_name = N'(local)';
GO

/* ========== 2) Nightly snapshots 01:30 ========== */
DECLARE @jobId uniqueidentifier;

EXEC msdb.dbo.sp_add_job
    @job_name = N'acctw_NightlySnapshots',
    @enabled = 1,
    @description = N'Harvest first, then snapshot disk/db/fees/usage for yesterday into acctw.',
    @job_id = @jobId OUTPUT;

EXEC msdb.dbo.sp_add_jobstep
    @job_id = @jobId,
    @step_name = N'HarvestThenNightly',
    @subsystem = N'TSQL',
    @database_name = N'micsprod',
    @command = N'
SET NOCOUNT ON;
EXEC acctw.HarvestDailyUsage;
EXEC acctw.NightlySnapshots; -- defaults to yesterday
',
    @on_success_action = 1,
    @on_fail_action = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = N'acctw_Nightly_0130',
    @enabled = 1,
    @freq_type = 4,
    @freq_interval = 1,
    @freq_subday_type = 1,
    @active_start_time = 13000; -- 01:30:00

EXEC msdb.dbo.sp_attach_schedule
    @job_id = @jobId,
    @schedule_name = N'acctw_Nightly_0130';

EXEC msdb.dbo.sp_add_jobserver @job_id = @jobId, @server_name = N'(local)';
GO

/* ========== 3) Month close 02:00 on the 1st ========== */
DECLARE @jobId uniqueidentifier;

EXEC msdb.dbo.sp_add_job
    @job_name = N'acctw_MonthClose',
    @enabled = 1,
    @description = N'Publish acctw.metric_monthly for prior calendar month.',
    @job_id = @jobId OUTPUT;

EXEC msdb.dbo.sp_add_jobstep
    @job_id = @jobId,
    @step_name = N'MonthClosePriorMonth',
    @subsystem = N'TSQL',
    @database_name = N'micsprod',
    @command = N'
SET NOCOUNT ON;
DECLARE @d date = DATEADD(month, -1, CAST(GETDATE() AS date));
DECLARE @y int = YEAR(@d);
DECLARE @m int = MONTH(@d);
EXEC acctw.HarvestDailyUsage;
EXEC acctw.NightlySnapshots @as_of_date = NULL;
EXEC acctw.MonthClose @billing_year = @y, @billing_month = @m;
',
    @on_success_action = 1,
    @on_fail_action = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name = N'acctw_MonthClose_1st_0200',
    @enabled = 1,
    @freq_type = 16,             -- monthly
    @freq_interval = 1,          -- day 1
    @freq_recurrence_factor = 1,
    @active_start_time = 20000;  -- 02:00:00

EXEC msdb.dbo.sp_attach_schedule
    @job_id = @jobId,
    @schedule_name = N'acctw_MonthClose_1st_0200';

EXEC msdb.dbo.sp_add_jobserver @job_id = @jobId, @server_name = N'(local)';
GO

PRINT 'acctw SQL Agent jobs created';
SELECT job_id, name, enabled FROM msdb.dbo.sysjobs WHERE name LIKE N'acctw_%' ORDER BY name;
GO
