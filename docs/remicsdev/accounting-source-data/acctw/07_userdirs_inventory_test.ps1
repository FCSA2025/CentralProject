#Requires -Version 3.0
<#
.SYNOPSIS
  Preflight: verify IIS userdirs path (DailyStorage source) and optionally compare to acct.fileStorage_temp.

.DESCRIPTION
  Run on the IIS / DailyStorage host (not the SQL box unless webdrive is mapped there).
  Path formula matches DailyStorage.cs:
    {WebDrive}\Inetpub\{SiteType}\mics\userdirs

  remicsdev example:  -WebDrive D: -SiteType remicsdev
  production example: -WebDrive D: -SiteType mics

.PARAMETER WebDrive
  Drive letter with colon, e.g. D:

.PARAMETER SiteType
  Inetpub site folder. Prod default: mics. remicsdev: remicsdev.

.PARAMETER SqlServer
  Optional. If set, queries micsprod.acct.fileStorage_temp for latest storage_date / operator count.

.PARAMETER Database
  Defaults to micsprod.

.PARAMETER SampleOperators
  How many top-level operator folders to deep-sample (default 3).

.PARAMETER MaxSampleSeconds
  Cap recursive sample time per operator (default 30).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string] $WebDrive = 'D:',

    [Parameter(Mandatory = $false)]
    [string] $SiteType = 'mics',

    [Parameter(Mandatory = $false)]
    [string] $SqlServer = '',

    [Parameter(Mandatory = $false)]
    [string] $Database = 'micsprod',

    [Parameter(Mandatory = $false)]
    [int] $SampleOperators = 3,

    [Parameter(Mandatory = $false)]
    [int] $MaxSampleSeconds = 30
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$outFile = Join-Path $scriptDir 'userdirs-inventory-out.txt'
$lines = New-Object System.Collections.Generic.List[string]

function Write-Both {
    param([string] $Text)
    $lines.Add($Text) | Out-Null
    Write-Host $Text
}

function Format-Bytes {
    param([long] $Bytes)
    if ($Bytes -ge 1GB) { return '{0:N2} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N2} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N2} KB' -f ($Bytes / 1KB) }
    return "$Bytes B"
}

$WebDrive = $WebDrive.TrimEnd('\')
if ($WebDrive -notmatch '^[A-Za-z]:$') {
    throw "WebDrive must look like 'D:' (got '$WebDrive')"
}

$userdirs = Join-Path $WebDrive "Inetpub\$SiteType\mics\userdirs"

Write-Both '=== acctw userdirs inventory test ==='
Write-Both ("Started:     {0:yyyy-MM-dd HH:mm:ss}" -f (Get-Date))
Write-Both "WebDrive:    $WebDrive"
Write-Both "SiteType:    $SiteType"
Write-Both "Resolved:    $userdirs"
Write-Both ''

if (-not (Test-Path -LiteralPath $userdirs)) {
    Write-Both 'RESULT: FAIL - path missing or inaccessible.'
    Write-Both 'Likely drive-mapping / wrong SiteType. DailyStorage will not populate fileStorage_temp.'
    $lines | Set-Content -LiteralPath $outFile -Encoding UTF8
    exit 2
}

$ops = @(Get-ChildItem -LiteralPath $userdirs -Directory -ErrorAction Stop | Sort-Object Name)
Write-Both ("Operator folders: {0}" -f $ops.Count)
if ($ops.Count -eq 0) {
    Write-Both 'RESULT: FAIL - path exists but has no operator subfolders.'
    $lines | Set-Content -LiteralPath $outFile -Encoding UTF8
    exit 3
}

$show = $ops | Select-Object -First 25
Write-Both ('Top folders (up to 25): ' + (($show | ForEach-Object { $_.Name }) -join ', '))
if ($ops.Count -gt 25) {
    Write-Both ("  ... and {0} more" -f ($ops.Count - 25))
}
Write-Both ''

# Prefer folders that look like real operators (have child dirs; not all-dashes names)
$candidates = @(
    $ops | Where-Object {
        $_.Name -notmatch '^[-_\.]+$' -and
        @(Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue).Count -gt 0
    }
)
if ($candidates.Count -eq 0) { $candidates = $ops }
$sample = $candidates | Select-Object -First $SampleOperators
Write-Both ("Deep sample ({0} operators, max {1}s each):" -f $sample.Count, $MaxSampleSeconds)

foreach ($op in $sample) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $fileCount = 0L
    $byteSum = 0L
    $truncated = $false
    try {
        $enum = [System.IO.Directory]::EnumerateFiles($op.FullName, '*', [System.IO.SearchOption]::AllDirectories)
        foreach ($f in $enum) {
            if ($sw.Elapsed.TotalSeconds -ge $MaxSampleSeconds) {
                $truncated = $true
                break
            }
            try {
                $fi = New-Object System.IO.FileInfo $f
                $fileCount++
                $byteSum += $fi.Length
            }
            catch {
                # skip inaccessible files
            }
        }
    }
    catch {
        Write-Both ("  {0}: ERROR {1}" -f $op.Name, $_.Exception.Message)
        continue
    }
    $flag = if ($truncated) { ' (truncated)' } else { '' }
    Write-Both ("  {0}: files={1:N0} bytes={2}{3}" -f $op.Name, $fileCount, (Format-Bytes $byteSum), $flag)
}

Write-Both ''

# Optional SQL compare
if ($SqlServer -ne '') {
    Write-Both "SQL check: $SqlServer / $Database / acct.fileStorage_temp"
    $sql = @"
SET NOCOUNT ON;
SELECT
  CONVERT(char(10), MAX(storage_date), 120) AS latest_storage_date,
  COUNT(*) AS file_rows,
  COUNT(DISTINCT RTRIM(operator)) AS distinct_operators
FROM acct.fileStorage_temp;
SELECT TOP 15 RTRIM(operator) AS oper, COUNT(*) AS n
FROM acct.fileStorage_temp
GROUP BY RTRIM(operator)
ORDER BY COUNT(*) DESC;
"@
    $tmpSql = Join-Path $env:TEMP ("acctw-userdirs-{0}.sql" -f [Guid]::NewGuid().ToString('N'))
    Set-Content -LiteralPath $tmpSql -Value $sql -Encoding ASCII
    try {
        $sqlOut = & sqlcmd -S $SqlServer -E -d $Database -I -W -s '|' -i $tmpSql 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Both "SQL RESULT: FAIL (sqlcmd exit $LASTEXITCODE)"
            $sqlOut | ForEach-Object { Write-Both ("  $_") }
        }
        else {
            Write-Both 'SQL RESULT: ok'
            $sqlOut | ForEach-Object { Write-Both ("  $_") }
            Write-Both ''
            Write-Both 'Compare: folder operators vs fileStorage_temp distinct_operators / latest_storage_date.'
            Write-Both 'If temp is empty or stale, DailyStorage.exe is not writing from this host/path.'
        }
    }
    catch {
        Write-Both ("SQL RESULT: FAIL - {0}" -f $_.Exception.Message)
        Write-Both 'Is sqlcmd on PATH? Is the SQL host reachable from this IIS box?'
    }
    finally {
        Remove-Item -LiteralPath $tmpSql -ErrorAction SilentlyContinue
    }
}
else {
    Write-Both 'SQL check skipped (pass -SqlServer to compare acct.fileStorage_temp).'
}

Write-Both ''
Write-Both 'RESULT: PASS - userdirs path accessible with operator folders.'
Write-Both ("Wrote: $outFile")

$lines | Set-Content -LiteralPath $outFile -Encoding UTF8
exit 0
