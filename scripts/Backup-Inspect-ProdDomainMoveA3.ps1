# A3 backup and read-only inspection for the ReMics production-domain move.
# Run in an elevated Windows PowerShell ISE session on the Windows Server 2012
# production DC. Backup-GPO writes backup files but this script does not change
# AD, DNS, SYSVOL, GPO settings, or GPO links.

#Requires -Version 4.0
#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [string]$ExpectedDc = 'WIN-BICBDCV88UR',
    [string]$DnsDomain = 'cloudmicsprod.ca',
    [string]$NetbiosDomain = 'CLOUDMICSPROD',
    [string]$ExpectedOperator = 'CLOUDMICSPROD\jscott',
    [string]$GpoGuid = '4AB59DD9-EF2A-4976-9452-92D831913CF8',
    [string]$GpoName = 'MICS IIS Server Rights',
    [string]$ExpectedServiceSid = 'S-1-5-21-222493761-4099781843-3581977685-1321',
    [string]$OutputBase = 'C:\Temp\ReMics-A3'
)

$ErrorActionPreference = 'Stop'
$script:Checks = @()
$script:ReportLines = @()

function Add-Result {
    param(
        [ValidateSet('PASS', 'FAIL', 'REVIEW', 'INFO')]
        [string]$Status,
        [string]$Name,
        [string]$Detail
    )

    $clean = ($Detail -replace '[\r\n]+', '; ').Trim()
    $line = '[{0}] {1} :: {2}' -f $Status, $Name, $clean
    $script:Checks += New-Object PSObject -Property @{
        Status = $Status
        Name   = $Name
        Detail = $clean
    }
    $script:ReportLines += $line
}

function Get-PrivilegeAssignments {
    param([string]$Path)

    $result = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^\s*(Se[A-Za-z]+)\s*=\s*(.*)\s*$') {
            $right = $Matches[1]
            $values = @($Matches[2] -split ',' | ForEach-Object {
                $_.Trim().TrimStart('*')
            } | Where-Object { $_ })
            $result[$right] = $values
        }
    }
    return $result
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outputRoot = Join-Path $OutputBase $stamp
$backupPath = Join-Path $outputRoot 'GpoBackup'
$htmlPath = Join-Path $outputRoot 'Mics-IIS-Server-Rights.html'
$xmlPath = Join-Path $outputRoot 'Mics-IIS-Server-Rights.xml'
$summaryPath = Join-Path $outputRoot 'A3-summary.txt'

Write-Host '[A3 1/6] Creating local output folder...'
New-Item -ItemType Directory -Force -Path $backupPath | Out-Null

$actualHost = $env:COMPUTERNAME
$actualIdentity = ([System.Security.Principal.WindowsIdentity]::GetCurrent()).Name

if ($actualHost -ieq $ExpectedDc) {
    Add-Result PASS 'Execution host' $actualHost
}
else {
    Add-Result FAIL 'Execution host' "Expected $ExpectedDc; found $actualHost"
}

if ($actualIdentity -ieq $ExpectedOperator) {
    Add-Result PASS 'Operator identity' $actualIdentity
}
else {
    Add-Result FAIL 'Operator identity' "Expected $ExpectedOperator; found $actualIdentity"
}

Write-Host '[A3 2/6] Loading Windows Server 2012 AD/GPO modules...'
try {
    Import-Module ActiveDirectory
    Import-Module GroupPolicy
    Add-Result PASS 'Required modules' 'ActiveDirectory and GroupPolicy imported'
}
catch {
    Add-Result FAIL 'Required modules' $_.Exception.Message
}

$guid = $GpoGuid.Trim('{}')
$policyRoot = Join-Path $env:SystemRoot "SYSVOL\sysvol\$DnsDomain\Policies\{$guid}"
$templatePath = Join-Path $policyRoot 'MACHINE\Microsoft\Windows NT\SecEdit\GptTmpl.inf'
$gptIniPath = Join-Path $policyRoot 'GPT.ini'

Write-Host '[A3 3/6] Reading GPO identity and versions...'
try {
    $gpo = Get-GPO -Guid $GpoGuid -Domain $DnsDomain
    if ($gpo.DisplayName -eq $GpoName) {
        Add-Result PASS 'GPO identity' "Name=$($gpo.DisplayName); GUID=$($gpo.Id)"
    }
    else {
        Add-Result FAIL 'GPO identity' "Expected $GpoName; found $($gpo.DisplayName)"
    }

    $dsVersion = [int]$gpo.Computer.DSVersion
    $sysvolVersion = [int]$gpo.Computer.SysvolVersion
    if ($dsVersion -eq $sysvolVersion) {
        Add-Result PASS 'GPO computer versions' "DSVersion=$dsVersion; SysvolVersion=$sysvolVersion"
    }
    else {
        Add-Result FAIL 'GPO computer versions' "DSVersion=$dsVersion; SysvolVersion=$sysvolVersion"
    }
}
catch {
    Add-Result FAIL 'GPO identity and versions' $_.Exception.Message
}

Write-Host '[A3 4/6] Backing up GPO and generating HTML/XML reports...'
try {
    $backup = Backup-GPO -Guid $GpoGuid -Domain $DnsDomain -Path $backupPath `
        -Comment 'ReMics domain move A3 pre-join backup'
    Add-Result PASS 'GPO backup' "BackupId=$($backup.Id); path=$backupPath"
}
catch {
    Add-Result FAIL 'GPO backup' $_.Exception.Message
}

try {
    Get-GPOReport -Guid $GpoGuid -Domain $DnsDomain -ReportType Html -Path $htmlPath
    Get-GPOReport -Guid $GpoGuid -Domain $DnsDomain -ReportType Xml -Path $xmlPath
    Add-Result PASS 'GPO reports' "HTML=$htmlPath; XML=$xmlPath"
}
catch {
    Add-Result FAIL 'GPO reports' $_.Exception.Message
}

Write-Host '[A3 5/6] Copying and parsing live SYSVOL policy files...'
if (Test-Path -LiteralPath $templatePath) {
    $templateCopy = Join-Path $outputRoot 'GptTmpl.inf'
    Copy-Item -LiteralPath $templatePath -Destination $templateCopy
    $templateHash = (Get-FileHash -LiteralPath $templatePath -Algorithm SHA256).Hash
    Add-Result PASS 'Live GptTmpl.inf' "SHA256=$templateHash; copy=$templateCopy"

    $assignments = Get-PrivilegeAssignments -Path $templatePath
    $expectedRights = @(
        'SeImpersonatePrivilege',
        'SeAssignPrimaryTokenPrivilege',
        'SeIncreaseQuotaPrivilege',
        'SeBatchLogonRight',
        'SeServiceLogonRight'
    )

    foreach ($right in $expectedRights) {
        if (-not $assignments.ContainsKey($right)) {
            Add-Result FAIL "Privilege right $right" 'Missing from live GptTmpl.inf'
            continue
        }

        $values = @($assignments[$right])
        Add-Result INFO "Privilege right $right" ($values -join ', ')

        if ($values -contains $ExpectedServiceSid) {
            Add-Result PASS "$right service SID" $ExpectedServiceSid
        }
        else {
            Add-Result FAIL "$right service SID" "Missing expected SID $ExpectedServiceSid"
        }
    }

    $unexpectedRights = @($assignments.Keys | Where-Object {
        $expectedRights -notcontains $_
    } | Sort-Object)
    if ($unexpectedRights.Count -eq 0) {
        Add-Result PASS 'Template privilege-right scope' 'Only the five intended rights are present'
    }
    else {
        Add-Result REVIEW 'Template privilege-right scope' "Additional rights: $($unexpectedRights -join ', ')"
    }

    $preservationCandidates = @{
        SeImpersonatePrivilege = @(
            'S-1-5-19', 'S-1-5-20', 'S-1-5-6', 'S-1-5-32-544', 'S-1-5-32-568'
        )
        SeAssignPrimaryTokenPrivilege = @(
            'S-1-5-19', 'S-1-5-20', 'S-1-5-6', 'S-1-5-32-544', 'S-1-5-32-568'
        )
        SeIncreaseQuotaPrivilege = @(
            'S-1-5-19', 'S-1-5-20', 'S-1-5-32-544', 'S-1-5-32-568'
        )
        SeBatchLogonRight = @(
            'S-1-5-6', 'S-1-5-32-544', 'S-1-5-32-568'
        )
        SeServiceLogonRight = @(
            'S-1-5-32-544', 'S-1-5-32-568'
        )
    }

    foreach ($right in $expectedRights) {
        if (-not $assignments.ContainsKey($right)) {
            continue
        }

        $missingCandidates = @($preservationCandidates[$right] | Where-Object {
            $assignments[$right] -notcontains $_
        })
        if ($missingCandidates.Count -gt 0) {
            Add-Result REVIEW "$right preservation comparison" "Not present in GPO list: $($missingCandidates -join ', ')"
        }
        else {
            Add-Result PASS "$right preservation comparison" 'All standard/IIS preservation candidates are present'
        }
    }
}
else {
    Add-Result FAIL 'Live GptTmpl.inf' "Not found: $templatePath"
}

if (Test-Path -LiteralPath $gptIniPath) {
    $gptCopy = Join-Path $outputRoot 'GPT.ini'
    Copy-Item -LiteralPath $gptIniPath -Destination $gptCopy
    $gptHash = (Get-FileHash -LiteralPath $gptIniPath -Algorithm SHA256).Hash
    $gptText = (Get-Content -LiteralPath $gptIniPath) -join '; '
    Add-Result PASS 'Live GPT.ini' "SHA256=$gptHash; content=$gptText; copy=$gptCopy"
}
else {
    Add-Result FAIL 'Live GPT.ini' "Not found: $gptIniPath"
}

Write-Host '[A3 6/6] Writing compact report...'
$failCount = @($script:Checks | Where-Object { $_.Status -eq 'FAIL' }).Count
$reviewCount = @($script:Checks | Where-Object { $_.Status -eq 'REVIEW' }).Count
$passCount = @($script:Checks | Where-Object { $_.Status -eq 'PASS' }).Count

$overall = if ($failCount -gt 0) {
    'FAIL'
}
elseif ($reviewCount -gt 0) {
    'REVIEW'
}
else {
    'PASS'
}

$header = @(
    '=== ReMics production-domain move A3 backup and inspection ===',
    "Generated=$(Get-Date -Format o)",
    "Host=$actualHost",
    "Identity=$actualIdentity",
    "ArtifactRoot=$outputRoot",
    ''
)
$footer = @(
    '',
    "SUMMARY PASS=$passCount REVIEW=$reviewCount FAIL=$failCount",
    "OVERALL=$overall",
    $(if ($overall -eq 'PASS') {
        'All scripted preservation comparisons passed.'
    }
    else {
        'A REVIEW result requires comparison with server39-before-secpol.inf before acceptance.'
    }),
    'Do not change the GPO or join the domain based only on this script.',
    '=== End A3 backup and inspection ==='
)

$completeReport = $header + $script:ReportLines + $footer
$completeReport | Set-Content -LiteralPath $summaryPath -Encoding ASCII
$completeReport
