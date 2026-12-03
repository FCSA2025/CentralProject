[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$EvidenceRoot = 'E:\DomainMoveEvidence\20261202-1211',

    [Parameter(Mandatory = $false)]
    [string]$LdapHost = '10.0.0.85',

    [Parameter(Mandatory = $false)]
    [string]$SearchBase = 'CN=Users,DC=cloudmicsprod,DC=ca',

    [Parameter(Mandatory = $false)]
    [string]$ExpectedUser = 'CLOUDMICSPROD\IISReMicsSer',

    [Parameter(Mandatory = $false)]
    [string]$ExpectedSam = 'IISReMicsSer',

    [Parameter(Mandatory = $false)]
    [string]$ExpectedSid =
        'S-1-5-21-222493761-4099781843-3581977685-1321'
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $EvidenceRoot -PathType Container)) {
    throw "Evidence root does not exist: $EvidenceRoot"
}

$credential = Get-Credential -UserName $ExpectedUser -Message @'
Enter the current production-domain IISReMicsSer credential.
The password is used only in memory for this LDAP bind/search test.
'@

if ($null -eq $credential) {
    throw 'A12 LDAP test cancelled before any bind was attempted.'
}

if ($credential.UserName -ine $ExpectedUser) {
    throw "Expected credential user $ExpectedUser; received $($credential.UserName)."
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$resultPath = Join-Path $EvidenceRoot "A12-Ldap-$stamp.txt"
if (Test-Path -LiteralPath $resultPath) {
    throw "Refusing to overwrite existing A12 evidence: $resultPath"
}

$ldapPath = "LDAP://$LdapHost/$SearchBase"
$status = 'FAIL'
$detail = 'LDAP test did not complete.'
$connection = $null

try {
    Add-Type -AssemblyName System.DirectoryServices.Protocols

    $identifier =
        New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier(
            $LdapHost,
            389,
            $false,
            $false
        )
    $connection =
        New-Object System.DirectoryServices.Protocols.LdapConnection(
            $identifier
        )
    $connection.AuthType =
        [System.DirectoryServices.Protocols.AuthType]::Negotiate
    $connection.Credential = $credential.GetNetworkCredential()
    $connection.SessionOptions.ProtocolVersion = 3
    $connection.SessionOptions.Signing = $true
    $connection.SessionOptions.Sealing = $true
    $connection.Timeout = New-TimeSpan -Seconds 15

    # Force the authenticated bind before performing the read.
    $connection.Bind()

    $filter =
        "(&(objectCategory=person)(objectClass=user)(sAMAccountName=$ExpectedSam))"
    $attributes = [string[]]@(
        'objectSid',
        'sAMAccountName',
        'userAccountControl'
    )
    $request = New-Object System.DirectoryServices.Protocols.SearchRequest(
        $SearchBase,
        $filter,
        [System.DirectoryServices.Protocols.SearchScope]::Subtree,
        $attributes
    )
    $response = [System.DirectoryServices.Protocols.SearchResponse](
        $connection.SendRequest($request)
    )
    if ($response.Entries.Count -ne 1) {
        throw "Expected exactly one $ExpectedSam result under $SearchBase; found $($response.Entries.Count)."
    }

    $match = $response.Entries[0]
    $actualSam = [string]$match.Attributes['samaccountname'][0]
    $actualDn = [string]$match.DistinguishedName
    $sidBytes = [byte[]]$match.Attributes['objectsid'][0]
    $actualSid = (
        New-Object System.Security.Principal.SecurityIdentifier($sidBytes, 0)
    ).Value
    $userAccountControl =
        [int]$match.Attributes['useraccountcontrol'][0]
    $isDisabled = (($userAccountControl -band 2) -ne 0)

    if ($actualSam -ine $ExpectedSam) {
        throw "Expected sAMAccountName $ExpectedSam; found $actualSam."
    }
    if ($actualSid -ine $ExpectedSid) {
        throw "Expected SID $ExpectedSid; found $actualSid."
    }
    if ($isDisabled) {
        throw "$ExpectedUser is disabled."
    }

    $status = 'PASS'
    $detail = "Authenticated bind and read succeeded; DN=$actualDn; SID=$actualSid; Enabled=True."
}
catch {
    $detail = $_.Exception.Message
}
finally {
    if ($null -ne $connection) {
        $connection.Dispose()
    }
    $credential = $null
}

$lines = @(
    '=== A12_LDAP_COPY_START ==='
    "captured_at=$((Get-Date).ToUniversalTime().ToString('o'))"
    "computer=$env:COMPUTERNAME"
    "ldap_path=$ldapPath"
    "bind_user=$ExpectedUser"
    "expected_sid=$ExpectedSid"
    "result=$status"
    "detail=$detail"
    'password_recorded=False'
    'mutation_commands_used=None'
    "OVERALL=$status"
    '=== A12_LDAP_COPY_END ==='
)

$lines | Out-File -LiteralPath $resultPath -Encoding utf8
$lines | Write-Output
Write-Output "EVIDENCE=$resultPath"

if ($status -ne 'PASS') {
    throw 'A12 LDAP bind/search test failed. See the evidence file above.'
}
