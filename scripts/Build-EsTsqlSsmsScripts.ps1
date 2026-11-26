#Requires -Version 5.1
<#
.SYNOPSIS
    Build SSMS-ready T-SQL scripts for remicsdev ES procs + remicsdev/micsprod jobs.

.NOTES
    Job scripts always IF EXISTS + sp_delete_job before sp_add_job (idempotent / re-runnable).
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path $PSScriptRoot -Parent
$Sync = Join-Path $Root 'docs\remicsdev\sql\es-tsql-sync'
$Rem = Join-Path $Sync 'remicsdev'
$Prod = Join-Path $Sync 'micsprod'
$Utf8 = New-Object System.Text.UTF8Encoding $false

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, $Utf8)
}

function New-IdempotentJobScript {
    param(
        [string]$OutPath,
        [string]$JobName,
        [string]$DatabaseName,
        [string]$JobBodyPath,
        [string]$HeaderComment,
        [string]$Description,
        [string]$ScheduleName = 'Run Every 20  mins.',
        [string]$CategoryName = 'Database Maintenance',
        [int]$Enabled = 0
    )

    $jobBody = Get-Content -LiteralPath $JobBodyPath -Raw
    $escaped = $jobBody -replace "'", "''"

    $sql = @"
/*
$HeaderComment

Idempotent: drops existing job by name before recreate (avoids Msg 14261).
Job left enabled=$Enabled.
*/
USE msdb;
GO

SET NOCOUNT ON;

DECLARE @ReturnCode INT = 0;
DECLARE @JobName sysname = N'$JobName';
DECLARE @ScheduleName sysname = N'$ScheduleName';
DECLARE @CategoryName sysname = N'$CategoryName';

IF NOT EXISTS (SELECT name FROM msdb.dbo.syscategories WHERE name = @CategoryName AND category_class = 1)
BEGIN
    EXEC @ReturnCode = msdb.dbo.sp_add_category
        @class = N'JOB',
        @type = N'LOCAL',
        @name = @CategoryName;
    IF (@@ERROR <> 0 OR @ReturnCode <> 0)
    BEGIN
        RAISERROR('sp_add_category failed', 16, 1);
        RETURN;
    END
END

IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = @JobName)
BEGIN
    EXEC msdb.dbo.sp_delete_job @job_name = @JobName;
END

EXEC @ReturnCode = msdb.dbo.sp_add_job
    @job_name = @JobName,
    @enabled = $Enabled,
    @description = N'$Description',
    @category_name = @CategoryName,
    @owner_login_name = N'sa';
IF (@@ERROR <> 0 OR @ReturnCode <> 0)
BEGIN
    RAISERROR('sp_add_job failed', 16, 1);
    RETURN;
END

EXEC @ReturnCode = msdb.dbo.sp_add_jobstep
    @job_name = @JobName,
    @step_name = N'AllSteps',
    @step_id = 1,
    @subsystem = N'TSQL',
    @database_name = N'$DatabaseName',
    @command = N'$escaped',
    @on_success_action = 1,
    @on_fail_action = 2;
IF (@@ERROR <> 0 OR @ReturnCode <> 0)
BEGIN
    RAISERROR('sp_add_jobstep failed', 16, 1);
    RETURN;
END

EXEC @ReturnCode = msdb.dbo.sp_update_job @job_name = @JobName, @start_step_id = 1;
IF (@@ERROR <> 0 OR @ReturnCode <> 0)
BEGIN
    RAISERROR('sp_update_job failed', 16, 1);
    RETURN;
END

IF EXISTS (SELECT 1 FROM msdb.dbo.sysschedules WHERE name = @ScheduleName)
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM msdb.dbo.sysjobs j
        JOIN msdb.dbo.sysjobschedules js ON js.job_id = j.job_id
        JOIN msdb.dbo.sysschedules s ON s.schedule_id = js.schedule_id
        WHERE j.name = @JobName AND s.name = @ScheduleName
    )
    BEGIN
        EXEC msdb.dbo.sp_attach_schedule
            @job_name = @JobName,
            @schedule_name = @ScheduleName;
    END
END
ELSE
BEGIN
    EXEC msdb.dbo.sp_add_jobschedule
        @job_name = @JobName,
        @name = @ScheduleName,
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_subday_type = 4,
        @freq_subday_interval = 20,
        @active_start_time = 0;
END

IF NOT EXISTS (
    SELECT 1
    FROM msdb.dbo.sysjobs j
    JOIN msdb.dbo.sysjobservers js ON js.job_id = j.job_id
    WHERE j.name = @JobName
)
BEGIN
    EXEC msdb.dbo.sp_add_jobserver @job_name = @JobName, @server_name = N'(local)';
END
GO

SELECT j.name, j.enabled, s.step_id, s.step_name, s.database_name, LEN(s.command) AS command_len
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
WHERE j.name = N'$JobName';
GO
"@

    $sql = $sql.Replace('d`$', 'd$')
    Write-Utf8NoBom $OutPath $sql
}

# --- 01 remicsdev procedures ---
$OutProcs = Join-Path $Sync 'SSMS_01_remicsdev_ES_procedures.sql'
$header = @'
/*
================================================================================
remicsdev - ES T-SQL procedures (synced with prod + remicsdev Select/Import fixes)
================================================================================
Run in SSMS against: EC2AMAZ-9DKDM82\REMICS_DEV
Database context: remicsdev

Order: Select, UpdateLK, Import, Validate, Update

Creates/replaces (DROP IF EXISTS then CREATE):
  usp_ESSelect, usp_ESUpdateLK, usp_ESImport, usp_ESValidate, usp_ESUpdate

Does NOT change: usp_ESLoad, usp_ESComplete, usp_ESValidateSite
================================================================================
*/
USE remicsdev;
GO

'@

$files = @(
    'usp_ESSelect.sql',
    'usp_ESUpdateLK.sql',
    'usp_ESImport.sql',
    'usp_ESValidate.sql',
    'usp_ESUpdate.sql'
)

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine($header.TrimEnd())
[void]$sb.AppendLine('')
foreach ($f in $files) {
    $path = Join-Path $Rem $f
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing $path" }
    $body = Get-Content -LiteralPath $path -Raw
    [void]$sb.AppendLine("-- ========== $f ==========")
    [void]$sb.AppendLine($body.TrimEnd())
    [void]$sb.AppendLine('')
}
Write-Utf8NoBom $OutProcs $sb.ToString()

# --- 02 remicsdev job ---
$OutJobDev = Join-Path $Sync 'SSMS_02_remicsdev_ProcessESFileSQL_job.sql'
New-IdempotentJobScript `
    -OutPath $OutJobDev `
    -JobName 'ProcessESFileSQL' `
    -DatabaseName 'remicsdev' `
    -JobBodyPath (Join-Path $Rem 'job_AllInOne.sql') `
    -HeaderComment @"
================================================================================
remicsdev - ProcessESFileSQL job (AllInOne, RelInbox paths)
================================================================================
Run in SSMS against: EC2AMAZ-9DKDM82\REMICS_DEV
Database context: msdb

Inbox:  \\10.0.0.39\d`$\updates\ESFiles\RelInbox
Done:   \\10.0.0.39\d`$\updates\ESFiles\RelInbox\RelCompleted
================================================================================
"@ `
    -Description 'ES AllInOne (synced with prod). Inbox \\10.0.0.39\d$\updates\ESFiles\RelInbox; completed RelCompleted. Separate from rewrite UnprocessedESFiles.' `
    -Enabled 0

# --- 02b micsprod / production job ---
$OutJobProd = Join-Path $Sync 'SSMS_02_micsprod_ESLoad_Production_AllInOne_job.sql'
New-IdempotentJobScript `
    -OutPath $OutJobProd `
    -JobName 'ESLoad - Production - AllInOne' `
    -DatabaseName 'micsprod' `
    -JobBodyPath (Join-Path $Prod 'job_AllInOne.sql') `
    -HeaderComment @"
================================================================================
micsprod - ESLoad - Production - AllInOne (RelInbox paths)
================================================================================
Run in SSMS against the instance that hosts this job (PRODSQL or local micsprod).
Database context: msdb  (step targets database micsprod)

Inbox:  \\10.0.0.104\d`$\updates\ESFiles\RelInbox
Done:   \\10.0.0.104\d`$\updates\ESFiles\RelInbox\RelCompleted

Apply proc fixes (SSMS_01 style for micsprod Select/Import) before enabling.
================================================================================
"@ `
    -Description 'ES AllInOne synced RelInbox. Inbox \\10.0.0.104\d$\updates\ESFiles\RelInbox; completed RelCompleted. Disabled until Transfer path cutover.' `
    -Enabled 0

# --- 01b micsprod minor proc fixes ---
$OutProcsProd = Join-Path $Sync 'SSMS_01_micsprod_ES_procedure_fixes.sql'
$prodHeader = @'
/*
================================================================================
micsprod - ES procedure minor fixes (Select harden + Import dbo)
================================================================================
Run in SSMS against the micsprod database on the target instance.

Creates/replaces (DROP IF EXISTS then CREATE):
  usp_ESSelect, usp_ESImport

LK / Update / UpdateLK on prod are already present - not changed here.
================================================================================
*/
USE micsprod;
GO

'@
$prodSb = New-Object System.Text.StringBuilder
[void]$prodSb.AppendLine($prodHeader.TrimEnd())
[void]$prodSb.AppendLine('')
foreach ($f in @('usp_ESSelect.sql', 'usp_ESImport.sql')) {
    $path = Join-Path $Prod $f
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing $path" }
    $body = Get-Content -LiteralPath $path -Raw
    [void]$prodSb.AppendLine("-- ========== $f ==========")
    [void]$prodSb.AppendLine($body.TrimEnd())
    [void]$prodSb.AppendLine('')
}
Write-Utf8NoBom $OutProcsProd $prodSb.ToString()

# Replace old update-only deploy script with pointer
$pointer = @'
/*
Superseded by the idempotent recreate script:

  docs/remicsdev/sql/es-tsql-sync/SSMS_02_micsprod_ESLoad_Production_AllInOne_job.sql

That script IF EXISTS drops ESLoad - Production - AllInOne then recreates it
(avoids Msg 14261 The specified @name already exists).
*/
'@
Write-Utf8NoBom (Join-Path $Prod 'deploy_job_AllInOne.sql') $pointer

Write-Host 'Wrote:'
foreach ($p in @($OutProcs, $OutProcsProd, $OutJobDev, $OutJobProd)) {
    Write-Host ("  {0}  ({1} bytes)" -f $p, (Get-Item -LiteralPath $p).Length)
}
