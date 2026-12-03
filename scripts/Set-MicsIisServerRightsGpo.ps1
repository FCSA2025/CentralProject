# Writes MICS IIS Server Rights user rights into the GPO security template.
# Run elevated on the cloudmicsprod domain controller (Windows Server 2012).
# Bypasses the GPMC Impersonate dialog that requires Administrators + SERVICE together.
# Docs: docs/remicsdev/prod-domain-move-plan.md (section 0.6). Prefer PowerShell ISE on 2012.

#Requires -RunAsAdministrator

param(
    [string]$GpoGuid = '4AB59DD9-EF2A-4976-9452-92D831913CF8',
    [string]$IisServiceSid = 'S-1-5-21-222493761-4099781843-3581977685-1321',
    [string]$DnsDomain = 'cloudmicsprod.ca'
)

$ErrorActionPreference = 'Stop'

$guid = $GpoGuid.Trim('{}')
$policyRoot = Join-Path $env:SystemRoot "SYSVOL\sysvol\$DnsDomain\Policies\{$guid}"
$seceditDir = Join-Path $policyRoot 'MACHINE\Microsoft\Windows NT\SecEdit'
$tmplPath = Join-Path $seceditDir 'GptTmpl.inf'
$gptPath = Join-Path $policyRoot 'GPT.ini'

if (-not (Test-Path -LiteralPath $policyRoot)) {
    throw "GPO folder not found: $policyRoot"
}

New-Item -ItemType Directory -Force -Path $seceditDir | Out-Null

$sid = "*$IisServiceSid"
$tmpl = @"
[Unicode]
Unicode=yes
[Version]
signature="`$CHICAGO$"
Revision=1
[Privilege Rights]
SeImpersonatePrivilege = *S-1-5-19,*S-1-5-20,*S-1-5-6,*S-1-5-32-544,$sid
SeAssignPrimaryTokenPrivilege = *S-1-5-32-544,$sid
SeIncreaseQuotaPrivilege = *S-1-5-32-544,$sid
SeBatchLogonRight = *S-1-5-32-544,$sid
SeServiceLogonRight = *S-1-5-32-544,$sid
"@

Set-Content -LiteralPath $tmplPath -Value $tmpl -Encoding Unicode
Write-Host "Wrote $tmplPath"

$version = 65536
if (Test-Path -LiteralPath $gptPath) {
    $existing = Get-Content -LiteralPath $gptPath
    foreach ($line in $existing) {
        if ($line -match '^\s*Version\s*=\s*(\d+)\s*$') {
            $current = [int]$Matches[1]
            $machine = [math]::Floor($current / 65536)
            $user = $current % 65536
            $version = (($machine + 1) * 65536) + $user
            break
        }
    }
}

$displayName = 'MICS IIS Server Rights'
$gpt = @"
[General]
Version=$version
displayName=$displayName
"@
Set-Content -LiteralPath $gptPath -Value $gpt -Encoding ASCII
Write-Host "Wrote $gptPath (Version=$version)"

Write-Host ''
Write-Host '--- GptTmpl.inf ---'
Get-Content -LiteralPath $tmplPath
Write-Host ''
Write-Host '--- GPT.ini ---'
Get-Content -LiteralPath $gptPath
Write-Host ''
Write-Host 'Done. Confirm IISReMicsSer SID if you have not already:'
Write-Host "  (New-Object System.Security.Principal.SecurityIdentifier('$IisServiceSid')).Translate([System.Security.Principal.NTAccount]).Value"
