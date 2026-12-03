# Generates the reviewed User Rights Assignment template for the ReMics
# production-domain move. Run in elevated Windows PowerShell ISE on the
# Windows Server 2012 production DC.
#
# This script DOES NOT modify AD, SYSVOL, or a GPO. Import the generated INF
# through Group Policy Management Editor -> Security Settings -> Import Policy.

#Requires -Version 4.0
#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [string]$ExpectedDc = 'WIN-BICBDCV88UR',
    [string]$DnsDomain = 'cloudmicsprod.ca',
    [string]$ExpectedOperator = 'CLOUDMICSPROD\jscott',
    [string]$ServiceSam = 'IISReMicsSer',
    [string]$ExpectedServiceSid = 'S-1-5-21-222493761-4099781843-3581977685-1321',
    [string]$OutputBase = 'C:\Temp\ReMics-A3-Correction'
)

$ErrorActionPreference = 'Stop'
$actualHost = $env:COMPUTERNAME
$actualIdentity = ([System.Security.Principal.WindowsIdentity]::GetCurrent()).Name

if ($actualHost -ine $ExpectedDc) {
    throw "Run this script on $ExpectedDc. Current host: $actualHost"
}

if ($actualIdentity -ine $ExpectedOperator) {
    throw "Run as $ExpectedOperator. Current identity: $actualIdentity"
}

Import-Module ActiveDirectory

$service = Get-ADUser -Identity $ServiceSam -Server $DnsDomain `
    -Properties Enabled, SID, MemberOf, PrimaryGroupID

if (-not $service.Enabled) {
    throw "$ServiceSam is disabled."
}

if ($service.SID.Value -ne $ExpectedServiceSid) {
    throw "Service SID mismatch. Expected $ExpectedServiceSid; found $($service.SID.Value)."
}

if ($service.PrimaryGroupID -ne 513 -or @($service.MemberOf).Count -ne 0) {
    throw "$ServiceSam is not Domain Users only. Stop for review."
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outputRoot = Join-Path $OutputBase $stamp
$templatePath = Join-Path $outputRoot 'Mics-IIS-Server-Rights-corrected.inf'
$summaryPath = Join-Path $outputRoot 'Mics-IIS-Server-Rights-corrected.txt'
New-Item -ItemType Directory -Force -Path $outputRoot | Out-Null

$serviceSid = "*$ExpectedServiceSid"

# These are the reviewed preservation lists. They retain the standard Windows
# service identities and IIS_IUSRS observed on server 39, plus Administrators
# and the dedicated production IIS service account.
$template = @"
[Unicode]
Unicode=yes
[Version]
signature="`$CHICAGO$"
Revision=1
[Privilege Rights]
SeImpersonatePrivilege = *S-1-5-19,*S-1-5-20,*S-1-5-6,*S-1-5-32-544,*S-1-5-32-568,$serviceSid
SeAssignPrimaryTokenPrivilege = *S-1-5-19,*S-1-5-20,*S-1-5-6,*S-1-5-32-544,*S-1-5-32-568,$serviceSid
SeIncreaseQuotaPrivilege = *S-1-5-19,*S-1-5-20,*S-1-5-32-544,*S-1-5-32-568,$serviceSid
SeBatchLogonRight = *S-1-5-6,*S-1-5-32-544,*S-1-5-32-568,$serviceSid
SeServiceLogonRight = *S-1-5-32-544,*S-1-5-32-568,$serviceSid
"@

Set-Content -LiteralPath $templatePath -Value $template -Encoding Unicode

$expectedLines = @(
    'Impersonate a client after authentication:',
    '  LOCAL SERVICE; NETWORK SERVICE; SERVICE; Administrators; IIS_IUSRS; CLOUDMICSPROD\IISReMicsSer',
    'Replace a process level token:',
    '  LOCAL SERVICE; NETWORK SERVICE; SERVICE; Administrators; IIS_IUSRS; CLOUDMICSPROD\IISReMicsSer',
    'Adjust memory quotas for a process:',
    '  LOCAL SERVICE; NETWORK SERVICE; Administrators; IIS_IUSRS; CLOUDMICSPROD\IISReMicsSer',
    'Log on as a batch job:',
    '  SERVICE; Administrators; IIS_IUSRS; CLOUDMICSPROD\IISReMicsSer',
    'Log on as a service:',
    '  Administrators; IIS_IUSRS; CLOUDMICSPROD\IISReMicsSer'
)

$hash = (Get-FileHash -LiteralPath $templatePath -Algorithm SHA256).Hash
$summary = @(
    '=== ReMics A3 corrected policy template ===',
    "Generated=$(Get-Date -Format o)",
    "Host=$actualHost",
    "Identity=$actualIdentity",
    "ServiceAccount=$($service.SamAccountName)",
    "ServiceSid=$($service.SID.Value)",
    "Template=$templatePath",
    "SHA256=$hash",
    '',
    'Expected assignments after supported GPMC import:'
) + $expectedLines + @(
    '',
    'READY_FOR_GPMC_IMPORT=True',
    'This script did not modify the GPO.',
    '=== End corrected policy template ==='
)

$summary | Set-Content -LiteralPath $summaryPath -Encoding ASCII
$summary
