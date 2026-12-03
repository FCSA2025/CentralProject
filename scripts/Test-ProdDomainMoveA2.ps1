# Read-only A2 verification for the ReMics production-domain move.
# Run in an elevated Windows PowerShell ISE session on the Windows Server 2012
# production domain controller. This script does not change AD, DNS, or GPOs.

#Requires -Version 4.0
#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [string]$ExpectedDc = 'WIN-BICBDCV88UR',
    [string]$DnsDomain = 'cloudmicsprod.ca',
    [string]$NetbiosDomain = 'CLOUDMICSPROD',
    [string]$OperatorSam = 'jscott',
    [string]$ServiceSam = 'IISReMicsSer',
    [string]$ExpectedServiceSid = 'S-1-5-21-222493761-4099781843-3581977685-1321',
    [string]$ComputerName = 'IIS-REMICS-PROD',
    [string]$OuName = 'MICS IIS',
    [string]$GpoGuid = '4AB59DD9-EF2A-4976-9452-92D831913CF8',
    [string]$GpoName = 'MICS IIS Server Rights',
    [string]$SiteDnsName = 'remicsdev.cloudmicsprod.ca',
    [string]$ExpectedSiteIp = '10.0.0.39',
    [string]$OutputDirectory = 'C:\Temp'
)

$ErrorActionPreference = 'Stop'
$script:Checks = @()
$domainControllerCount = $null

function Add-Check {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('PASS', 'FAIL', 'REVIEW', 'INFO')]
        [string]$Status,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Detail
    )

    $cleanDetail = ($Detail -replace '[\r\n]+', '; ').Trim()
    $script:Checks += New-Object PSObject -Property @{
        Status = $Status
        Name   = $Name
        Detail = $cleanDetail
    }
}

function Add-ExceptionCheck {
    param(
        [string]$Name,
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    Add-Check -Status FAIL -Name $Name -Detail $ErrorRecord.Exception.Message
}

function Test-StringSetEqual {
    param(
        [string[]]$Actual,
        [string[]]$Expected
    )

    $actualNormalized = @($Actual | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object -Unique)
    $expectedNormalized = @($Expected | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object -Unique)
    return (($actualNormalized -join '|') -eq ($expectedNormalized -join '|'))
}

$domainDn = 'DC=' + ($DnsDomain -replace '\.', ',DC=')
$ouDn = "OU=$OuName,$domainDn"
$expectedComputerDn = "CN=$ComputerName,$ouDn"
$expectedComputerFqdn = "$ComputerName.$DnsDomain"
$expectedOperator = "$NetbiosDomain\$OperatorSam"

try {
    $os = Get-CimInstance Win32_OperatingSystem
    $isServer2012 = ($os.Caption -match 'Windows Server 2012')
    if ($isServer2012) {
        Add-Check PASS 'Windows version' "$($os.Caption); version $($os.Version)"
    }
    else {
        Add-Check REVIEW 'Windows version' "Expected Windows Server 2012; found $($os.Caption), version $($os.Version)"
    }
}
catch {
    Add-ExceptionCheck 'Windows version' $_
}

$actualHost = $env:COMPUTERNAME
if ($actualHost -ieq $ExpectedDc) {
    Add-Check PASS 'Execution host' $actualHost
}
else {
    Add-Check FAIL 'Execution host' "Expected $ExpectedDc; found $actualHost"
}

$actualIdentity = ([System.Security.Principal.WindowsIdentity]::GetCurrent()).Name
if ($actualIdentity -ieq $expectedOperator) {
    Add-Check PASS 'Operator identity' $actualIdentity
}
else {
    Add-Check FAIL 'Operator identity' "Expected $expectedOperator; found $actualIdentity"
}

$modulesReady = $true
try {
    Import-Module ActiveDirectory
    Add-Check PASS 'ActiveDirectory module' 'Imported successfully'
}
catch {
    $modulesReady = $false
    Add-ExceptionCheck 'ActiveDirectory module' $_
}

try {
    Import-Module GroupPolicy
    Add-Check PASS 'GroupPolicy module' 'Imported successfully'
}
catch {
    $modulesReady = $false
    Add-ExceptionCheck 'GroupPolicy module' $_
}

if ($modulesReady) {
    try {
        $domain = Get-ADDomain -Identity $DnsDomain
        $domainMatches = (($domain.DNSRoot -ieq $DnsDomain) -and
            ($domain.NetBIOSName -ieq $NetbiosDomain) -and
            ($domain.DistinguishedName -ieq $domainDn))

        if ($domainMatches) {
            Add-Check PASS 'Production domain' "DNS=$($domain.DNSRoot); NetBIOS=$($domain.NetBIOSName); DN=$($domain.DistinguishedName)"
        }
        else {
            Add-Check FAIL 'Production domain' "Expected DNS=$DnsDomain, NetBIOS=$NetbiosDomain, DN=$domainDn; found DNS=$($domain.DNSRoot), NetBIOS=$($domain.NetBIOSName), DN=$($domain.DistinguishedName)"
        }
    }
    catch {
        Add-ExceptionCheck 'Production domain' $_
    }

    try {
        $dc = Get-ADDomainController -Identity $actualHost
        if ($dc.HostName -and $dc.Domain -ieq $DnsDomain) {
            Add-Check PASS 'Domain-controller role' "Host=$($dc.HostName); domain=$($dc.Domain); site=$($dc.Site); IPv4=$($dc.IPv4Address)"
        }
        else {
            Add-Check FAIL 'Domain-controller role' "The execution host was not returned as a DC for $DnsDomain"
        }
    }
    catch {
        Add-ExceptionCheck 'Domain-controller role' $_
    }

    try {
        $domainControllers = @(Get-ADDomainController -Filter *)
        $domainControllerCount = $domainControllers.Count
        $dcNames = @($domainControllers | Select-Object -ExpandProperty HostName | Sort-Object)
        if ($domainControllerCount -eq 1) {
            Add-Check PASS 'Domain-controller inventory' "Single-DC domain: $($dcNames[0]); partner replication is not applicable"
        }
        elseif ($domainControllerCount -gt 1) {
            Add-Check PASS 'Domain-controller inventory' "Count=$domainControllerCount; $($dcNames -join ', ')"
        }
        else {
            Add-Check FAIL 'Domain-controller inventory' 'No domain controllers were returned'
        }
    }
    catch {
        Add-ExceptionCheck 'Domain-controller inventory' $_
    }

    try {
        $operator = Get-ADUser -Identity $OperatorSam -Properties Enabled, SID
        if ($operator.Enabled) {
            Add-Check PASS 'Operator account enabled' "SamAccountName=$($operator.SamAccountName); SID=$($operator.SID.Value)"
        }
        else {
            Add-Check FAIL 'Operator account enabled' "$OperatorSam is disabled"
        }

        $domainAdmins = @(Get-ADGroupMember -Identity 'Domain Admins' -Recursive)
        $operatorIsDomainAdmin = @($domainAdmins | Where-Object {
            $_.SID -and $_.SID.Value -eq $operator.SID.Value
        }).Count -eq 1

        if ($operatorIsDomainAdmin) {
            Add-Check PASS 'Operator Domain Admin membership' "$expectedOperator is an effective member of Domain Admins"
        }
        else {
            Add-Check FAIL 'Operator Domain Admin membership' "$expectedOperator was not found recursively in Domain Admins"
        }
    }
    catch {
        Add-ExceptionCheck 'Operator account and authority' $_
    }

    try {
        $service = Get-ADUser -Identity $ServiceSam -Properties `
            Enabled, PasswordNeverExpires, PasswordExpired, LockedOut,
            AccountExpirationDate, SID, MemberOf, PrimaryGroupID

        if ($service.Enabled) {
            Add-Check PASS 'Service account enabled' "$NetbiosDomain\$ServiceSam is enabled"
        }
        else {
            Add-Check FAIL 'Service account enabled' "$NetbiosDomain\$ServiceSam is disabled"
        }

        if ($service.SID.Value -eq $ExpectedServiceSid) {
            Add-Check PASS 'Service account SID' $service.SID.Value
        }
        else {
            Add-Check FAIL 'Service account SID' "Expected $ExpectedServiceSid; found $($service.SID.Value)"
        }

        if ($service.PasswordNeverExpires) {
            Add-Check PASS 'Service password policy' 'PasswordNeverExpires=True'
        }
        else {
            Add-Check FAIL 'Service password policy' 'PasswordNeverExpires is not True'
        }

        if (-not $service.PasswordExpired -and -not $service.LockedOut -and $null -eq $service.AccountExpirationDate) {
            Add-Check PASS 'Service account availability' 'PasswordExpired=False; LockedOut=False; AccountExpirationDate=<none>'
        }
        else {
            Add-Check FAIL 'Service account availability' "PasswordExpired=$($service.PasswordExpired); LockedOut=$($service.LockedOut); AccountExpirationDate=$($service.AccountExpirationDate)"
        }

        $directMemberships = @($service.MemberOf)
        if ($service.PrimaryGroupID -eq 513 -and $directMemberships.Count -eq 0) {
            Add-Check PASS 'Service direct memberships' 'Primary group is Domain Users (RID 513); no additional direct groups'
        }
        else {
            $directText = if ($directMemberships.Count -eq 0) { '<none>' } else { $directMemberships -join ' | ' }
            Add-Check FAIL 'Service direct memberships' "Expected Domain Users primary group only; PrimaryGroupID=$($service.PrimaryGroupID); MemberOf=$directText"
        }

        $effectiveGroups = @(Get-ADPrincipalGroupMembership -Identity $service |
            Select-Object -ExpandProperty Name |
            Sort-Object -Unique)
        Add-Check INFO 'Service effective groups' ($effectiveGroups -join ', ')

        $privilegedNames = @(
            'Domain Admins',
            'Enterprise Admins',
            'Schema Admins',
            'Administrators',
            'Account Operators',
            'Server Operators',
            'Backup Operators'
        )
        $unexpectedPrivileged = @($effectiveGroups | Where-Object { $privilegedNames -contains $_ })
        if ($unexpectedPrivileged.Count -eq 0) {
            Add-Check PASS 'Service privileged memberships' 'No privileged group membership detected'
        }
        else {
            Add-Check FAIL 'Service privileged memberships' ($unexpectedPrivileged -join ', ')
        }
    }
    catch {
        Add-ExceptionCheck 'Service account checks' $_
    }

    try {
        $ou = Get-ADOrganizationalUnit -Identity $ouDn
        Add-Check PASS 'Target OU' $ou.DistinguishedName
    }
    catch {
        Add-ExceptionCheck 'Target OU' $_
    }

    try {
        $computerLdapFilter = "(&(objectCategory=computer)(sAMAccountName=$ComputerName`$))"
        $computerObjects = @(Get-ADComputer -LDAPFilter $computerLdapFilter -Properties Enabled, DNSHostName, SID)

        if ($computerObjects.Count -eq 1) {
            Add-Check PASS 'Computer object count' 'Exactly one domain-wide sAMAccountName match'
            $computer = $computerObjects[0]

            if ($computer.Enabled) {
                Add-Check PASS 'Computer object enabled' $computer.DistinguishedName
            }
            else {
                Add-Check FAIL 'Computer object enabled' "$($computer.DistinguishedName) is disabled"
            }

            if ($computer.DistinguishedName -ieq $expectedComputerDn) {
                Add-Check PASS 'Computer object OU' $computer.DistinguishedName
            }
            else {
                Add-Check FAIL 'Computer object OU' "Expected $expectedComputerDn; found $($computer.DistinguishedName)"
            }

            $dnsHostValue = if ([string]::IsNullOrWhiteSpace($computer.DNSHostName)) {
                '<blank on pre-created object>'
            }
            else {
                $computer.DNSHostName
            }
            Add-Check INFO 'Computer object DNSHostName' $dnsHostValue
            Add-Check INFO 'Computer object SID' $computer.SID.Value
        }
        else {
            $matches = @($computerObjects | Select-Object -ExpandProperty DistinguishedName)
            Add-Check FAIL 'Computer object count' "Expected exactly one domain-wide match; found $($computerObjects.Count): $($matches -join ' | ')"
        }

        $fqdnMatches = @(Get-ADComputer -Filter "DNSHostName -eq '$expectedComputerFqdn'" -Properties DNSHostName)
        if ($fqdnMatches.Count -le 1) {
            $detail = if ($fqdnMatches.Count -eq 0) {
                'No object currently has the target DNSHostName; acceptable for a pre-created computer'
            }
            else {
                $fqdnMatches[0].DistinguishedName
            }
            Add-Check PASS 'Computer DNSHostName uniqueness' $detail
        }
        else {
            Add-Check FAIL 'Computer DNSHostName uniqueness' "Multiple objects use ${expectedComputerFqdn}: $(@($fqdnMatches.DistinguishedName) -join ' | ')"
        }
    }
    catch {
        Add-ExceptionCheck 'Computer object checks' $_
    }

    try {
        $gpo = Get-GPO -Guid $GpoGuid -Domain $DnsDomain

        if ($gpo.DisplayName -eq $GpoName) {
            Add-Check PASS 'GPO identity' "Name=$($gpo.DisplayName); GUID=$($gpo.Id)"
        }
        else {
            Add-Check FAIL 'GPO identity' "Expected $GpoName; found $($gpo.DisplayName)"
        }

        if ($gpo.GpoStatus.ToString() -eq 'AllSettingsEnabled') {
            Add-Check PASS 'GPO status' $gpo.GpoStatus.ToString()
        }
        else {
            Add-Check FAIL 'GPO status' "Expected AllSettingsEnabled; found $($gpo.GpoStatus)"
        }

        $dsVersion = [int]$gpo.Computer.DSVersion
        $sysvolVersion = [int]$gpo.Computer.SysvolVersion
        if ($dsVersion -eq $sysvolVersion) {
            Add-Check PASS 'GPO computer versions' "DSVersion=$dsVersion; SysvolVersion=$sysvolVersion"
        }
        else {
            Add-Check FAIL 'GPO computer versions' "DSVersion=$dsVersion; SysvolVersion=$sysvolVersion"
        }

        if ($null -eq $gpo.WmiFilter) {
            Add-Check PASS 'GPO WMI filter' 'No WMI filter'
        }
        else {
            Add-Check REVIEW 'GPO WMI filter' "Unexpected WMI filter: $($gpo.WmiFilter.Name)"
        }

        $inheritance = Get-GPInheritance -Target $ouDn -Domain $DnsDomain
        $targetLinks = @($inheritance.GpoLinks | Where-Object { $_.GpoId -eq $gpo.Id })
        if ($targetLinks.Count -eq 1 -and $targetLinks[0].Enabled) {
            Add-Check PASS 'GPO target-OU link' "Target=$ouDn; Enabled=$($targetLinks[0].Enabled); Enforced=$($targetLinks[0].Enforced); Order=$($targetLinks[0].Order)"
        }
        else {
            Add-Check FAIL 'GPO target-OU link' "Expected one enabled link on $ouDn; found $($targetLinks.Count)"
        }

        $reportXmlText = Get-GPOReport -Guid $GpoGuid -Domain $DnsDomain -ReportType Xml
        [xml]$reportXml = $reportXmlText
        $linkNodes = @($reportXml.SelectNodes("//*[local-name()='LinksTo']"))
        $linkDescriptions = @()
        foreach ($linkNode in $linkNodes) {
            $pathNode = $linkNode.SelectSingleNode("./*[local-name()='SOMPath']")
            $enabledNode = $linkNode.SelectSingleNode("./*[local-name()='Enabled']")
            $pathText = if ($null -eq $pathNode) { '<missing path>' } else { $pathNode.InnerText }
            $enabledText = if ($null -eq $enabledNode) { '<missing enabled>' } else { $enabledNode.InnerText }
            $linkDescriptions += "$pathText (Enabled=$enabledText)"
        }

        $expectedPathSuffix = "/$OuName"
        $onlyExpectedLink = ($linkNodes.Count -eq 1 -and
            $linkDescriptions[0] -match ([regex]::Escape($expectedPathSuffix) + ' \(Enabled=true\)$'))
        if ($onlyExpectedLink) {
            Add-Check PASS 'GPO link scope' $linkDescriptions[0]
        }
        else {
            $linkText = if ($linkDescriptions.Count -eq 0) { '<no links>' } else { $linkDescriptions -join ' | ' }
            Add-Check FAIL 'GPO link scope' "Expected one enabled link ending in $expectedPathSuffix; found $linkText"
        }

        $permissions = @(Get-GPPermission -Guid $GpoGuid -Domain $DnsDomain -All)
        $permissionDescriptions = @($permissions | ForEach-Object {
            "$($_.Trustee.Name)=$($_.Permission)"
        } | Sort-Object)
        Add-Check INFO 'GPO permissions' ($permissionDescriptions -join ', ')

        $applyPermissions = @($permissions | Where-Object { $_.Permission -eq 'GpoApply' })
        $normalComputerApply = @($applyPermissions | Where-Object {
            $_.Trustee.Name -in @('Authenticated Users', 'Domain Computers', $ComputerName)
        })
        if ($normalComputerApply.Count -gt 0) {
            Add-Check PASS 'GPO Apply permission' (@($normalComputerApply | ForEach-Object {
                $_.Trustee.Name
            }) -join ', ')
        }
        elseif ($applyPermissions.Count -gt 0) {
            Add-Check REVIEW 'GPO Apply permission' "Apply entries require manual membership review: $(@($applyPermissions.Trustee.Name) -join ', ')"
        }
        else {
            Add-Check FAIL 'GPO Apply permission' 'No GpoApply permission was returned'
        }
    }
    catch {
        Add-ExceptionCheck 'GPO checks' $_
    }

    try {
        $aRecords = @(Resolve-DnsName -Name $SiteDnsName -Server '127.0.0.1' -Type A |
            Where-Object { $_.Type -eq 'A' } |
            Select-Object -ExpandProperty IPAddress)
        if (Test-StringSetEqual -Actual $aRecords -Expected @($ExpectedSiteIp)) {
            Add-Check PASS 'Production DNS A record' "$SiteDnsName -> $($aRecords -join ', ')"
        }
        else {
            Add-Check FAIL 'Production DNS A record' "Expected only $ExpectedSiteIp; found $($aRecords -join ', ')"
        }
    }
    catch {
        Add-ExceptionCheck 'Production DNS A record' $_
    }
}

try {
    $requiredShares = @('SYSVOL', 'NETLOGON')
    $shares = @(Get-SmbShare | Select-Object -ExpandProperty Name)
    $missingShares = @($requiredShares | Where-Object { $shares -notcontains $_ })
    if ($missingShares.Count -eq 0) {
        Add-Check PASS 'DC shares' 'SYSVOL and NETLOGON are published'
    }
    else {
        Add-Check FAIL 'DC shares' "Missing: $($missingShares -join ', ')"
    }
}
catch {
    Add-ExceptionCheck 'DC shares' $_
}

try {
    $dcdiagOutput = @(& dcdiag.exe /test:Advertising /test:SysVolCheck /test:NetLogons 2>&1)
    $dcdiagFailures = @($dcdiagOutput | Where-Object {
        $_ -match 'failed test|fatal'
    })
    if ($LASTEXITCODE -eq 0 -and $dcdiagFailures.Count -eq 0) {
        Add-Check PASS 'DCDIAG core tests' 'Advertising, SysVolCheck, and NetLogons passed'
    }
    else {
        $failureText = if ($dcdiagFailures.Count -eq 0) {
            "dcdiag exit code $LASTEXITCODE"
        }
        else {
            $dcdiagFailures -join ' | '
        }
        Add-Check FAIL 'DCDIAG core tests' $failureText
    }
}
catch {
    Add-ExceptionCheck 'DCDIAG core tests' $_
}

if ($domainControllerCount -eq 1) {
    Add-Check PASS 'AD replication topology' 'Single-DC domain; there are no inbound replication partners to test'
}
else {
    try {
        $repadminOutput = @(& repadmin.exe /showrepl $actualHost /errorsonly 2>&1)
        $repadminFailures = @($repadminOutput | Where-Object {
            $_ -match 'failed|1722|8453|access is denied'
        })
        if ($LASTEXITCODE -eq 0 -and $repadminFailures.Count -eq 0) {
            Add-Check PASS 'AD replication errors' 'repadmin /showrepl /errorsonly returned no errors'
        }
        else {
            $failureText = if ($repadminFailures.Count -eq 0) {
                "repadmin exit code $LASTEXITCODE"
            }
            else {
                $repadminFailures -join ' | '
            }
            Add-Check FAIL 'AD replication errors' $failureText
        }
    }
    catch {
        Add-ExceptionCheck 'AD replication errors' $_
    }
}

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

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
}
$outputPath = Join-Path $OutputDirectory "A2-ProdDomainObjects-$stamp.txt"

$reportLines = @()
$reportLines += '=== ReMics production-domain move A2 verification ==='
$reportLines += "Generated=$(Get-Date -Format o)"
$reportLines += "Host=$actualHost"
$reportLines += "Identity=$actualIdentity"
$reportLines += ''
foreach ($check in $script:Checks) {
    $reportLines += ('[{0}] {1} :: {2}' -f $check.Status, $check.Name, $check.Detail)
}
$reportLines += ''
$reportLines += "SUMMARY PASS=$passCount REVIEW=$reviewCount FAIL=$failCount"
$reportLines += "OVERALL=$overall"
$reportLines += "OUTPUT=$outputPath"
$reportLines += '=== End A2 verification ==='

$reportLines | Set-Content -LiteralPath $outputPath -Encoding ASCII
$reportLines
