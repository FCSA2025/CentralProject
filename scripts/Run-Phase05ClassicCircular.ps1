#Requires -Version 5.1
<#
.SYNOPSIS
    Run Phase 0.5 classic circular fixtures through ProcessESFileSQL / ProcessTSFileSQL.
#>
[CmdletBinding()]
param(
    [ValidateSet('Both', 'ES', 'TS')]
    [string]$FileType = 'Both',
    [int]$SettleSeconds = 8,
    [int]$MaxWaitSeconds = 180
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path $PSScriptRoot -Parent
$InvokeSql = Join-Path $PSScriptRoot 'Invoke-RemicsDevSql.ps1'
$FixRoot = Join-Path $RepoRoot 'tests\remicsdev\fixtures\files\classic-circular\phase05'
$EsFix = Join-Path $FixRoot 'es'
$TsFix = Join-Path $FixRoot 'ts'

$EsInbox = 'D:\updates\ESFiles\RelInbox'
$EsDone = Join-Path $EsInbox 'RelCompleted'
$TsInbox = 'D:\updates\_phase0\TSFiles\RelInbox'
$TsDone = Join-Path $TsInbox 'RelCompleted'
$TsInboxUnc = '\\10.0.0.39\d$\updates\_phase0\TSFiles\RelInbox'
$TsProdUnc = '\\10.0.0.67\d$\updates\TSFiles\RelInbox'
# job text uses mixed case variants
$TsProdUncAlt = '\\10.0.0.67\d$\Updates\TSFiles\RelInbox'

foreach ($d in @($EsInbox, $EsDone, $TsInbox, $TsDone)) {
    if (-not (Test-Path -LiteralPath $d)) {
        New-Item -ItemType Directory -Force -Path $d | Out-Null
    }
}

function Invoke-Sql([string]$Database, [string]$Query) {
    & $InvokeSql -Database $Database -Query $Query
}

function Wait-JobIdle([string]$JobName) {
    $deadline = (Get-Date).AddSeconds($MaxWaitSeconds)
    do {
        $raw = Invoke-Sql -Database msdb -Query @"
SELECT TOP 1 ISNULL(r.run_status, -1) AS run_status
FROM msdb.dbo.sysjobs j
LEFT JOIN msdb.dbo.sysjobactivity a ON a.job_id = j.job_id
OUTER APPLY (
    SELECT TOP 1 run_status
    FROM msdb.dbo.sysjobhistory h
    WHERE h.job_id = j.job_id AND h.step_id = 0
    ORDER BY h.instance_id DESC
) r
WHERE j.name = N'$JobName'
ORDER BY a.session_id DESC;
"@
        Start-Sleep -Seconds 2
        $busy = Invoke-Sql -Database msdb -Query @"
SELECT COUNT(*) AS c
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobactivity a ON a.job_id = j.job_id
WHERE j.name = N'$JobName' AND a.stop_execution_date IS NULL AND a.start_execution_date IS NOT NULL;
"@
        if ($busy -match '\|1\b' -or $busy -match '(?m)^1$') {
            continue
        }
        break
    } while ((Get-Date) -lt $deadline)
}

function Start-NamedJob([string]$JobName) {
    Invoke-Sql -Database msdb -Query "EXEC msdb.dbo.sp_start_job @job_name = N'$JobName';" | Out-Null
    Start-Sleep -Seconds $SettleSeconds
    Wait-JobIdle -JobName $JobName
}

function Drop-Fixture {
    param([string]$Source, [string]$Inbox, [string]$Submitter, [string]$Pdf)
    $stamp = Get-Date -Format 'yyMMddHHmmss'
    $destName = '{0}_{1}_{2}.txt' -f $Submitter, $stamp, $Pdf
    $dest = Join-Path $Inbox $destName
    Copy-Item -LiteralPath $Source -Destination $dest -Force
    Write-Host "Dropped $dest"
    return $destName
}

function Get-EsOutcome([string]$FileName) {
    Invoke-Sql -Database remicsdev -Query @"
SELECT TOP 1 OriginalFileName, Username, SelectedYN, ImportedYN, ValidatedYN, UpdatedYN, CompletedYN, ErrorYN, ActiveWorkingFileYN
FROM t_ProcessingFilesListES
WHERE OriginalFileName = N'$FileName'
ORDER BY ID DESC;

SELECT TOP 20 LineNumber, LEFT(WORKING, 40) AS working40, ErrorYN, LEFT(ISNULL(ErrorList,''), 200) AS err
FROM t_ESLoadRaw
WHERE OriginalFileName = N'$FileName' AND ErrorYN = 'Y'
ORDER BY LineNumber;
"@
}

function Get-TsOutcome([string]$FileName) {
    Invoke-Sql -Database ReMicsProd -Query @"
SELECT TOP 1 OriginalFileName, Username, SelectedYN, ImportedYN, ValidatedYN, UpdatedYN, CompletedYN, ErrorYN, ActiveWorkingFileYN
FROM t_ProcessingFilesListTS
WHERE OriginalFileName = N'$FileName'
ORDER BY ID DESC;

SELECT TOP 20 LineNumber, LEFT(WORKING, 40) AS working40, ErrorYN, LEFT(ISNULL(ErrorList,''), 200) AS err
FROM t_TSLoadRaw
WHERE OriginalFileName = N'$FileName' AND ErrorYN = 'Y'
ORDER BY LineNumber;
"@
}

function Set-TsJobInbox([string]$FromPath, [string]$ToPath) {
    # Replace path text inside all ProcessTSFileSQL step commands
    $q = @"
DECLARE @jobId UNIQUEIDENTIFIER = (SELECT job_id FROM msdb.dbo.sysjobs WHERE name = N'ProcessTSFileSQL');
DECLARE @step INT = 1, @max INT, @cmd NVARCHAR(MAX), @new NVARCHAR(MAX);
SELECT @max = MAX(step_id) FROM msdb.dbo.sysjobsteps WHERE job_id = @jobId;
WHILE @step <= @max
BEGIN
    SELECT @cmd = command FROM msdb.dbo.sysjobsteps WHERE job_id = @jobId AND step_id = @step;
    SET @new = REPLACE(@cmd, N'$FromPath', N'$ToPath');
    SET @new = REPLACE(@new, N'$($FromPath.ToLower())', N'$ToPath');
    IF @new <> @cmd
        EXEC msdb.dbo.sp_update_jobstep @job_id = @jobId, @step_id = @step, @command = @new;
    SET @step += 1;
END
"@
    Invoke-Sql -Database msdb -Query $q | Out-Null
}

$results = New-Object System.Collections.Generic.List[object]

try {
    if ($FileType -in @('Both', 'ES')) {
        Write-Host '=== ES cycle ==='
        $esFiles = @(
            @{ Pdf = 'p05es01a'; Src = 'p05es_01_add.txt' },
            @{ Pdf = 'p05es02n'; Src = 'p05es_02_n.txt' },
            @{ Pdf = 'p05es03u'; Src = 'p05es_03_u.txt' },
            @{ Pdf = 'p05es04b'; Src = 'p05es_04_b.txt' },
            @{ Pdf = 'p05es05d'; Src = 'p05es_05_del.txt' }
        )
        foreach ($f in $esFiles) {
            $src = Join-Path $EsFix $f.Src
            $name = Drop-Fixture -Source $src -Inbox $EsInbox -Submitter 'fwmda' -Pdf $f.Pdf
            Start-NamedJob -JobName 'ProcessESFileSQL'
            $out = Get-EsOutcome -FileName $name
            Write-Host $out
            $results.Add([pscustomobject]@{ Type = 'ES'; File = $name; Src = $f.Src; Detail = $out })
            # Clear active if stuck
            Invoke-Sql -Database remicsdev -Query "UPDATE t_ProcessingFilesListES SET ActiveWorkingFileYN='N' WHERE ActiveWorkingFileYN='Y';" | Out-Null
            Start-Sleep -Seconds 2
        }
        $esLeft = Invoke-Sql -Database remicsdev -Query "SELECT COUNT(*) AS c FROM main.me_site WHERE location = N'=P05ES1';"
        Write-Host "ES remaining me_site =P05ES1: $esLeft"
    }

    if ($FileType -in @('Both', 'TS')) {
        Write-Host '=== Point ProcessTSFileSQL at clean _phase0 inbox ==='
        Set-TsJobInbox -FromPath $TsProdUnc -ToPath $TsInboxUnc
        Set-TsJobInbox -FromPath $TsProdUncAlt -ToPath $TsInboxUnc
        # also lowercase updates path variant
        Set-TsJobInbox -FromPath '\\10.0.0.67\d$\updates\TSFiles\RelInbox' -ToPath $TsInboxUnc

        Write-Host '=== TS cycle ==='
        # Skip Blank (B): classic TS validate rejects B (A/D/N/U only). See phase05 README.
        $tsFiles = @(
            @{ Pdf = 'p05ts01a'; Src = 'p05ts_01_add.txt' },
            @{ Pdf = 'p05ts02n'; Src = 'p05ts_02_n.txt' },
            @{ Pdf = 'p05ts03u'; Src = 'p05ts_03_u.txt' },
            @{ Pdf = 'p05ts05d'; Src = 'p05ts_05_del.txt' }
        )
        foreach ($f in $tsFiles) {
            $src = Join-Path $TsFix $f.Src
            $name = Drop-Fixture -Source $src -Inbox $TsInbox -Submitter 'fwmda' -Pdf $f.Pdf
            Start-NamedJob -JobName 'ProcessTSFileSQL'
            $out = Get-TsOutcome -FileName $name
            Write-Host $out
            $results.Add([pscustomobject]@{ Type = 'TS'; File = $name; Src = $f.Src; Detail = $out })
            Invoke-Sql -Database ReMicsProd -Query "UPDATE t_ProcessingFilesListTS SET ActiveWorkingFileYN='N' WHERE ActiveWorkingFileYN='Y';" | Out-Null
            Start-Sleep -Seconds 2
        }
        $tsLeft = Invoke-Sql -Database ReMicsProd -Query "SELECT COUNT(*) AS c FROM main.mt_site WHERE location IN (N'Q9P501', N'Q9P502');"
        Write-Host "TS remaining mt_site Q9P501/Q9P502: $tsLeft"
    }
}
finally {
    if ($FileType -in @('Both', 'TS')) {
        Write-Host '=== Restore ProcessTSFileSQL to 67 RelInbox ==='
        Set-TsJobInbox -FromPath $TsInboxUnc -ToPath $TsProdUnc
        # ensure disabled
        Invoke-Sql -Database msdb -Query "EXEC msdb.dbo.sp_update_job @job_name=N'ProcessTSFileSQL', @enabled=0; EXEC msdb.dbo.sp_update_job @job_name=N'ProcessESFileSQL', @enabled=0;" | Out-Null
    }
}

Write-Host '=== DONE ==='
$results | ForEach-Object { Write-Host ("[{0}] {1} ({2})" -f $_.Type, $_.File, $_.Src) }
