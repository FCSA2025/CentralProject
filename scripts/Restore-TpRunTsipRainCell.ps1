#Requires -Version 5.1
<#
.SYNOPSIS
    Roll back the 2026-11-03 rain-cell change in the development TSIP program.

.DESCRIPTION
    Restores D:\develbat\TpRunTsip.exe to build 261028-1025 (2026-10-28)
    and restores TeSubCalc.cs to the source that matches that program.
    The saved files live in docs/remicsdev/tsip-raincell-2026-11-03/before.
    Refuses to run while TpRunTsip.exe is running, and refuses if the
    backup hash does not match its sidecar.
    Does not read or write D:\prod\bin.

.EXAMPLE
    .\Restore-TpRunTsipRainCell.ps1
#>
[CmdletBinding()]
param(
    [string]$DeployPath = 'D:\develbat\TpRunTsip.exe',
    [string]$SourcePath = 'D:\MicsBatchProgs\MicsBat\TpRunTsip\TeSubCalc.cs'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$before = Join-Path $repoRoot 'docs\remicsdev\tsip-raincell-2026-11-03\before'
$backupExe = Join-Path $before 'TpRunTsip.exe'
$backupSource = Join-Path $before 'TeSubCalc.cs'

$running = Get-Process -Name 'TpRunTsip' -ErrorAction SilentlyContinue
if ($running) {
    throw "TpRunTsip.exe is running (pid $($running.Id -join ', ')). Wait until it exits, then restore."
}

if (-not (Test-Path -LiteralPath $backupExe)) {
    throw "Backup executable not found: $backupExe"
}
if (-not (Test-Path -LiteralPath $backupSource)) {
    throw "Backup source not found: $backupSource"
}

$sidecar = $backupExe + '.sha256.txt'
if (-not (Test-Path -LiteralPath $sidecar)) {
    throw "Hash sidecar not found: $sidecar"
}

$expected = $null
foreach ($line in Get-Content -LiteralPath $sidecar) {
    if ($line -like 'SHA256=*') {
        $expected = $line.Substring(7).Trim()
    }
}
if (-not $expected) {
    throw "Sidecar has no SHA256 line: $sidecar"
}

$actual = (Get-FileHash -LiteralPath $backupExe -Algorithm SHA256).Hash
if ($actual -ne $expected) {
    throw "Backup hash $actual does not match sidecar $expected. Not restoring."
}

Copy-Item -LiteralPath $backupExe -Destination $DeployPath -Force
$restored = (Get-FileHash -LiteralPath $DeployPath -Algorithm SHA256).Hash
if ($restored -ne $expected) {
    throw "Restored exe hash $restored does not match $expected."
}

Copy-Item -LiteralPath $backupSource -Destination $SourcePath -Force

Write-Host "Restored $DeployPath"
Write-Host "Restored $SourcePath"
Write-Host "SHA256 $restored"
Get-Item -LiteralPath $DeployPath | Format-List Name, Length, LastWriteTime
