#Requires -Version 5.1
<#
.SYNOPSIS
    Apply ES T-SQL sync procs + AllInOne ProcessESFileSQL job on remicsdev.

.DESCRIPTION
    1) Creates D:\updates\ESFiles\RelInbox and RelCompleted on this host (IIS inbox).
    2) Deploys usp_ESSelect, usp_ESUpdateLK, usp_ESImport, usp_ESValidate, usp_ESUpdate.
    3) Replaces SQL Agent job ProcessESFileSQL with a single AllInOne step (prod shape).
    Job is disabled by default.
#>
[CmdletBinding()]
param(
    [switch]$Enabled
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path $PSScriptRoot -Parent
$SyncDir = Join-Path $RepoRoot 'docs\remicsdev\sql\es-tsql-sync'
$RemicsDir = Join-Path $SyncDir 'remicsdev'
$InvokeSql = Join-Path $PSScriptRoot 'Invoke-RemicsDevSql.ps1'
$JobName = 'ProcessESFileSQL'
$ScheduleName = 'Run Every 20  mins.'
$Inbox = 'D:\updates\ESFiles\RelInbox'
$Completed = Join-Path $Inbox 'RelCompleted'
$jobEnabledFlag = if ($Enabled.IsPresent) { 1 } else { 0 }

if (-not (Test-Path -LiteralPath $InvokeSql)) { throw "Missing $InvokeSql" }

$procFiles = @(
    'usp_ESSelect.sql',
    'usp_ESUpdateLK.sql',
    'usp_ESImport.sql',
    'usp_ESValidate.sql',
    'usp_ESUpdate.sql'
) | ForEach-Object { Join-Path $RemicsDir $_ }

$jobBodyPath = Join-Path $RemicsDir 'job_AllInOne.sql'
foreach ($f in ($procFiles + @($jobBodyPath))) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Missing $f" }
}

Write-Host "=== Ensuring RelInbox folders ==="
New-Item -ItemType Directory -Force -Path $Inbox, $Completed | Out-Null
Write-Host "Inbox: $Inbox"
Write-Host "Completed: $Completed"

foreach ($f in $procFiles) {
    Write-Host "=== Deploying $(Split-Path $f -Leaf) ==="
    & $InvokeSql -Database remicsdev -InputFile $f
}

$escaped = ((Get-Content -LiteralPath $jobBodyPath -Raw) -replace "'", "''")
$TempSql = Join-Path $env:TEMP 'deploy-process-es-file-sql-allinone.sql'

$ddl = @"
SET NOCOUNT ON;

IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'$JobName')
BEGIN
    EXEC msdb.dbo.sp_delete_job @job_name = N'$JobName';
END

EXEC msdb.dbo.sp_add_job
    @job_name = N'$JobName',
    @enabled = $jobEnabledFlag,
    @description = N'ES AllInOne (synced with prod). Inbox \\10.0.0.39\d$\updates\ESFiles\RelInbox; completed RelCompleted. Separate from rewrite UnprocessedESFiles.';

EXEC msdb.dbo.sp_add_jobstep
    @job_name = N'$JobName',
    @step_name = N'AllSteps',
    @step_id = 1,
    @subsystem = N'TSQL',
    @database_name = N'remicsdev',
    @command = N'$escaped',
    @on_success_action = 1,
    @on_fail_action = 2;

IF EXISTS (SELECT 1 FROM msdb.dbo.sysschedules WHERE name = N'$ScheduleName')
BEGIN
    EXEC msdb.dbo.sp_attach_schedule
        @job_name = N'$JobName',
        @schedule_name = N'$ScheduleName';
END
ELSE
BEGIN
    EXEC msdb.dbo.sp_add_jobschedule
        @job_name = N'$JobName',
        @name = N'$ScheduleName',
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_subday_type = 4,
        @freq_subday_interval = 20,
        @active_start_time = 0;
END

EXEC msdb.dbo.sp_add_jobserver @job_name = N'$JobName';
"@

Set-Content -Path $TempSql -Value $ddl -Encoding UTF8
Write-Host "=== Deploying $JobName (enabled=$jobEnabledFlag) ==="
& $InvokeSql -Database msdb -InputFile $TempSql
Remove-Item $TempSql -Force -ErrorAction SilentlyContinue

$verify = @"
SELECT name FROM remicsdev.sys.procedures
WHERE name IN ('usp_ESSelect','usp_ESImport','usp_ESValidate','usp_ESUpdate','usp_ESUpdateLK','usp_ESLoad','usp_ESComplete')
ORDER BY name;

SELECT j.name, j.enabled, s.step_id, s.step_name, s.database_name
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
WHERE j.name = N'$JobName'
ORDER BY s.step_id;
"@
& $InvokeSql -Database msdb -Query $verify
Write-Host "=== Done. Job $JobName enabled=$jobEnabledFlag ==="
