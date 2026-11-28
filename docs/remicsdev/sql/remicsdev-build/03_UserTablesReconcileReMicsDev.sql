/*
  Create the User Tables Reconcile job on production.

  Where:  SSMS on WIN-P1HBPCLS6V4\PRODSQL (SQL Server 2014).
  Writes: one disabled SQL Agent job, ReMics User Tables Reconcile.
          The step runs in ReMicsDev and calls web.ReconcileUserTables.
  When @RunDryTest = 1 it also writes one DRY row to
  ReMicsDev.web.user_tables_reconcile_run. A dry run does not change
  web.user_tables.

  First run: leave the flags below as they are. Read the DRY grid.
  The counts are what a live run would change.

  Second run, after that grid looks right: set @StartJob = 1.
  That starts the disabled job once. The job step is a live reconcile.

  Nightly 02:30 stays off until @EnableJob = 1.

  web.ReconcileUserTables and the two log tables must already be on
  ReMicsDev (overlay). This script does not create them.
*/
SET NOCOUNT ON;

DECLARE @ProdServer sysname = N'WIN-P1HBPCLS6V4\PRODSQL';
DECLARE @JobName sysname = N'ReMics User Tables Reconcile';
DECLARE @ScheduleName sysname = N'ReMics Nightly 0230';
DECLARE @DbName sysname = N'ReMicsDev';
DECLARE @EnableJob bit = 0;
DECLARE @RunDryTest bit = 1;
DECLARE @StartJob bit = 0;

DECLARE @cmd nvarchar(max);
DECLARE @jobId uniqueidentifier;
DECLARE @dryRunId int;
DECLARE @beforeRun int;

IF @@SERVERNAME <> @ProdServer
BEGIN
    RAISERROR('Run this on %s. This session is %s.', 16, 1, @ProdServer, @@SERVERNAME);
    RETURN;
END

IF DB_ID(@DbName) IS NULL
BEGIN
    RAISERROR('Database %s is not on this instance.', 16, 1, @DbName);
    RETURN;
END

IF OBJECT_ID(N'ReMicsDev.web.ReconcileUserTables', N'P') IS NULL
   OR OBJECT_ID(N'ReMicsDev.web.user_tables_reconcile_run', N'U') IS NULL
   OR OBJECT_ID(N'ReMicsDev.web.user_tables_reconcile_log', N'U') IS NULL
BEGIN
    RAISERROR('ReMicsDev is missing web.ReconcileUserTables or the reconcile log tables. Apply the overlay before this job.', 16, 1);
    RETURN;
END

SET @cmd = N'SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
EXEC web.ReconcileUserTables
    @Operator = NULL,
    @DryRun = 0,
    @SyncValidstat = 1;';

SELECT @jobId = job_id
FROM msdb.dbo.sysjobs
WHERE name = @JobName;

IF @jobId IS NULL
BEGIN
    EXEC msdb.dbo.sp_add_job
        @job_name = @JobName,
        @enabled = @EnableJob,
        @description = N'ReMicsDev: reconcile web.user_tables with physical TS, ES, and TSIP parm tables. Created disabled.',
        @job_id = @jobId OUTPUT;

    EXEC msdb.dbo.sp_add_jobstep
        @job_id = @jobId,
        @step_name = N'Reconcile TS ES TSIP',
        @subsystem = N'TSQL',
        @database_name = @DbName,
        @command = @cmd,
        @on_success_action = 1,
        @on_fail_action = 2;

    EXEC msdb.dbo.sp_add_jobschedule
        @job_id = @jobId,
        @name = @ScheduleName,
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_subday_type = 1,
        @active_start_time = 23000;

    EXEC msdb.dbo.sp_add_jobserver
        @job_id = @jobId,
        @server_name = N'(LOCAL)';
END
ELSE
BEGIN
    EXEC msdb.dbo.sp_update_job
        @job_id = @jobId,
        @enabled = @EnableJob,
        @description = N'ReMicsDev: reconcile web.user_tables with physical TS, ES, and TSIP parm tables.';

    IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobsteps WHERE job_id = @jobId AND step_id = 1)
        EXEC msdb.dbo.sp_update_jobstep
            @job_id = @jobId,
            @step_id = 1,
            @step_name = N'Reconcile TS ES TSIP',
            @subsystem = N'TSQL',
            @database_name = @DbName,
            @command = @cmd,
            @on_success_action = 1,
            @on_fail_action = 2;
    ELSE
        EXEC msdb.dbo.sp_add_jobstep
            @job_id = @jobId,
            @step_name = N'Reconcile TS ES TSIP',
            @subsystem = N'TSQL',
            @database_name = @DbName,
            @command = @cmd,
            @on_success_action = 1,
            @on_fail_action = 2;

    IF NOT EXISTS (
        SELECT 1
        FROM msdb.dbo.sysjobschedules AS js
        JOIN msdb.dbo.sysschedules AS s ON s.schedule_id = js.schedule_id
        WHERE js.job_id = @jobId AND s.name = @ScheduleName
    )
        EXEC msdb.dbo.sp_add_jobschedule
            @job_id = @jobId,
            @name = @ScheduleName,
            @enabled = 1,
            @freq_type = 4,
            @freq_interval = 1,
            @freq_subday_type = 1,
            @active_start_time = 23000;

    IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysjobservers WHERE job_id = @jobId)
        EXEC msdb.dbo.sp_add_jobserver
            @job_id = @jobId,
            @server_name = N'(LOCAL)';
END

SELECT
    j.name AS job_name,
    j.enabled,
    s.database_name,
    s.step_name
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobsteps AS s ON s.job_id = j.job_id
WHERE j.job_id = @jobId;

IF @RunDryTest = 1
BEGIN
    SELECT @beforeRun = ISNULL(MAX(run_id), 0)
    FROM ReMicsDev.web.user_tables_reconcile_run;

    EXEC ReMicsDev.web.ReconcileUserTables
        @Operator = NULL,
        @DryRun = 1,
        @SyncValidstat = 1;

    SELECT @dryRunId = MAX(run_id)
    FROM ReMicsDev.web.user_tables_reconcile_run
    WHERE run_id > @beforeRun AND mode = 'DRY';

    SELECT
        run_id,
        started_at,
        finished_at,
        mode,
        deleted_orphans,
        inserted_missing,
        updated_validstat
    FROM ReMicsDev.web.user_tables_reconcile_run
    WHERE run_id = @dryRunId;

    SELECT TOP (30)
        action,
        operator,
        tabletype,
        file_name,
        detail
    FROM ReMicsDev.web.user_tables_reconcile_log
    WHERE run_id = @dryRunId
    ORDER BY log_id;
END

IF @StartJob = 1
    EXEC msdb.dbo.sp_start_job @job_name = @JobName;
