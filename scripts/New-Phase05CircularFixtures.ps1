#Requires -Version 5.1
<#
.SYNOPSIS
    Generate Phase 0.5 classic circular ES/TS fixtures with full A/N/U/D(+B) cmd coverage.

.DESCRIPTION
    Writes disposable classic-job fixtures under
    tests/remicsdev/fixtures/files/classic-circular/phase05/

    Designed for ProcessESFileSQL (ESFiles\RelInbox) and ProcessTSFileSQL
    (TSFiles\RelInbox), NOT MeUpdate/seq10 rewrite trees.

    ES ZK cmd is field 3 (parse_working_column index 3): ZK,N,{cmd},...
    SK/AK/CK cmd is field 2: SK,{cmd},...

.PARAMETER Submitter
    Staging filename prefix when copying to inbox (default fwmda).
#>
[CmdletBinding()]
param(
    [string]$Submitter = 'fwmda'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path $PSScriptRoot -Parent
$OutRoot = Join-Path $RepoRoot 'tests\remicsdev\fixtures\files\classic-circular\phase05'
$EsOut = Join-Path $OutRoot 'es'
$TsOut = Join-Path $OutRoot 'ts'
$OptOut = Join-Path $OutRoot 'optional'
New-Item -ItemType Directory -Force -Path $EsOut, $TsOut, $OptOut | Out-Null

$stamp = Get-Date -Format 'yyyy.MM.dd HH:mm:ss'
$Submitter = $Submitter.Trim()
if (-not $Submitter) { throw 'Submitter required' }

function Write-Utf8([string]$Path, [string[]]$Lines) {
    $text = ($Lines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($Path, $text, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "Wrote $Path"
}

# --- ES body builders (classic RelInbox / usp_ES*) ---
function Get-EsSiteBlock {
    param(
        [ValidateSet('A', 'D', 'U', 'N', 'B')]
        [string]$Cmd,
        [string]$SiteName = 'PHASE05 ES1',
        [string]$Elev0 = '0.00',
        [string]$Elev180 = '0.00',
        [string]$Notc = ' '
    )
    # ZK cmd is COMMA FIELD 3 (not field 2). Proven ISED/LEO shape: ZK,N,{cmd},...
    @(
        "SK,$Cmd,U,=P05ES1,$SiteName,AB,DND,FE,2022.01.17,12:08"
        'SD,54-45-02.28N,110-03-12.23W,701.0,A,2,5, , ,1994.05.20'
        "AK,$Cmd,U,=P05ES1,=P05ES1-1, ,5, , ,2022.01.17,12:08"
        'AT,6A,TS050C06,2.8,-2.20,300.00,300.00,2.7,176.63,27.51'
        'AR,3C,TS050C04,2.8,-3.10,300.00,300.00,0.0,0.0'
        'AS,ANIKE2,TS, ,W,107.0,0.0'
        "ZK,N,$Cmd,N,=P05ES1,=P05ES1-1,0.00,$Elev0,1.00, ,1994.05.24,14:03"
        "ZK,N,$Cmd,N,=P05ES1,=P05ES1-1,180.00,$Elev180,1.00, ,1994.05.24,14:03"
        "CK,$Cmd,U,=P05ES1,=P05ES1-1,1,$Notc,2022.01.18,11:34"
        'CT,6005640.00,V,2.5,2.5,16.80,DFL250,D7503,5, ,B'
        'CR, , , , , ,-158.0,-138.0,-138.0, , ,'
        "CK,$Cmd,U,=P05ES1,=P05ES1-1,2,$Notc,2022.01.18,11:34"
        'CT,6010640.00,V,2.5,2.5,16.80,DFL250,D7503,5, ,B'
        'CR, , , , , ,-158.0,-138.0,-138.0, , ,'
    )
}

function Write-EsFile {
    param([string]$Name, [string]$Label, [string]$Cmd, [hashtable]$SiteArgs = @{})
    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add('*===========================================================================')
    [void]$lines.Add("* ES-PDF: $Name, Phase 0.5 classic circular $Label ($Cmd) $stamp")
    [void]$lines.Add('* Row coverage: TE,TD,SK,SD,AK,AT,AR,AS,ZK,CK,CT,CR')
    [void]$lines.Add("* Cmd coverage this file: SK/AK/CK/ZK = $Cmd (ZK uses field-3 cmd)")
    [void]$lines.Add('*===========================================================================')
    [void]$lines.Add("TE,U,$Name, ,2022.01.17,12:08")
    [void]$lines.Add('TD,')
    foreach ($row in (Get-EsSiteBlock -Cmd $Cmd @SiteArgs)) { [void]$lines.Add($row) }
    Write-Utf8 (Join-Path $EsOut "$Name.txt") $lines.ToArray()
}

Write-EsFile -Name 'p05es_01_add' -Label 'ADD' -Cmd 'A'
Write-EsFile -Name 'p05es_02_n' -Label 'NOCHANGE' -Cmd 'N'
Write-EsFile -Name 'p05es_03_u' -Label 'UPDATE' -Cmd 'U' -SiteArgs @{
    SiteName = 'PHASE05 ES1-UPD'
    Elev0    = '1.50'
    Elev180  = '2.50'
    Notc     = 'U'
}
Write-EsFile -Name 'p05es_04_b' -Label 'BLANK' -Cmd 'B'
Write-EsFile -Name 'p05es_05_del' -Label 'DELETE' -Cmd 'D'

# Optional LK (location rename) - after add, before del; restore with reverse LK or re-add
$lk = @(
    '*==========================================================================='
    '* ES-PDF: p05es_lk, Phase 0.5 OPTIONAL location rename (LK) - classic only'
    '* Apply ONLY while =P05ES1 exists. Renames to =P05ESX then back with reverse file.'
    "* $stamp"
    '*==========================================================================='
    'TE,U,P05ESLK, ,2022.01.17,12:08'
    'TD,'
    'LK,=P05ES1,=P05ESX,'
)
Write-Utf8 (Join-Path $OptOut 'p05es_lk_to_p05esx.txt') $lk
$lkBack = @(
    '*==========================================================================='
    '* ES-PDF: p05es_lk_back, reverse LK =P05ESX -> =P05ES1'
    "* $stamp"
    '*==========================================================================='
    'TE,U,P05ESLKB, ,2022.01.17,12:08'
    'TD,'
    'LK,=P05ESX,=P05ES1,'
)
Write-Utf8 (Join-Path $OptOut 'p05es_lk_back_to_p05es1.txt') $lkBack

# --- TS body (2-site hop, disposable Q9P5*) ---
function Get-TsHop {
    param(
        [ValidateSet('A', 'D', 'U', 'N', 'B')]
        [string]$Cmd,
        [string]$LocA,
        [string]$LocB,
        [string]$NameA,
        [string]$NameB,
        [string]$AzimA = '120.28',
        [string]$AzimB = '300.35'
    )
    @(
        '*##############################################################################'
        "SK,$Cmd, ,$LocA,$NameA,70-00-00.00N,130-00-00.00W,7.0, ,"
        'SD,ON,DND,5, , , , , , , , ,FT'
        '*====  Phase05 hop A'
        "AK,$Cmd,U,$LocA,$LocB,14C,11, ,"
        "AQ,TR,VHLP2-15,59.3,$AzimA,-0.21,7.48,N, , , , , , ,"
        'AO, , , , , , , , , , , , , , ,'
        '*+++++++++++++++++++++++++++++++++++++++++++++ Freq Loss'
        "CK,$Cmd,U,$LocA,$LocB,14C,E1, ,"
        'CT, , , ,14520000.00,B,11,3.7, , ,DFLT40, ,23.0, ,D7540, ,5,B4'
        'CR,14995000.00,B,11, , ,DFLT40, ,D7540, ,5,B4'
        'CQ,0.0,-40.8, , , , , ,'
        'CO, , , , , , , ,'
        "CK,$Cmd, ,$LocA,$LocB,14C,E2, ,"
        'CT, , , ,14560000.00,B,11,3.7, , ,DFLT40, ,23.0,16.4,D7540, ,5,B4'
        'CR,15035000.00,B,11, , ,DFLT40, ,D7540, ,5,B4'
        'CQ,0.0,-40.8, , , , , ,'
        'CO, , , , , , , ,'
        '*##############################################################################'
        "SK,$Cmd, ,$LocB,$NameB,69-58-00.00N,129-55-00.00W,2.3, ,"
        'SD,ON,DND,5, , , , , , , , ,FT'
        '*====  Phase05 hop B'
        "AK,$Cmd,U,$LocB,$LocA,14C,11, ,"
        "AQ,TR,VHLP2-15,40.0,$AzimB,0.16,7.48,N, , , , , , ,"
        'AO, , , , , , , , , , , , , , ,'
        '*+++++++++++++++++++++++++++++++++++++++++++++ Freq Loss'
        "CK,$Cmd,U,$LocB,$LocA,14C,E1, ,"
        'CT, , , ,14995000.00,B,11,3.7, , ,DFLT40, ,23.0, ,D7540, ,5,B4'
        'CR,14520000.00,B,11, , ,DFLT40, ,D7540, ,5,B4'
        'CQ,0.0,-40.5, , , , , ,'
        'CO, , , , , , , ,'
        "CK,$Cmd, ,$LocB,$LocA,14C,E2, ,"
        'CT, , , ,15035000.00,B,11,3.7, , ,DFLT40, ,23.0,16.4,D7540, ,5,B4'
        'CR,14560000.00,B,11, , ,DFLT40, ,D7540, ,5,B4'
        'CQ,0.0,-40.5, , , , , ,'
        'CO, , , , , , , ,'
    )
}

function Write-TsFile {
    param([string]$Name, [string]$Label, [string]$Cmd, [hashtable]$HopArgs = @{})
    $defaults = @{
        LocA  = 'Q9P501'
        LocB  = 'Q9P502'
        NameA = 'P05TS-A'
        NameB = 'P05TS-B'
    }
    foreach ($k in $HopArgs.Keys) { $defaults[$k] = $HopArgs[$k] }
    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add("* TS-PDF: $Name, Phase 0.5 classic circular $Label ($Cmd) $stamp")
    [void]$lines.Add('* Row coverage: TT,SK,SD,AK,AQ,AO,CK,CT,CR,CQ,CO (2-site hop)')
    [void]$lines.Add("* Cmd coverage this file: SK/AK/CK = $Cmd")
    [void]$lines.Add('*')
    [void]$lines.Add("TT,U,$Name,,,,")
    foreach ($row in (Get-TsHop -Cmd $Cmd @defaults)) { [void]$lines.Add($row) }
    Write-Utf8 (Join-Path $TsOut "$Name.txt") $lines.ToArray()
}

Write-TsFile -Name 'p05ts_01_add' -Label 'ADD' -Cmd 'A'
Write-TsFile -Name 'p05ts_02_n' -Label 'NOCHANGE' -Cmd 'N'
Write-TsFile -Name 'p05ts_03_u' -Label 'UPDATE' -Cmd 'U' -HopArgs @{
    NameA = 'P05TS-A-UPD'
    NameB = 'P05TS-B-UPD'
    AzimA = '121.00'
    AzimB = '301.00'
}
# Classic TS validate rejects Blank-Out (B). Keep file as expected-fail / contrast vs ES.
Write-TsFile -Name 'p05ts_04_b_EXPECTED_FAIL' -Label 'BLANK-EXPECTED-FAIL' -Cmd 'B'
Write-TsFile -Name 'p05ts_05_del' -Label 'DELETE' -Cmd 'D'

$manifest = [ordered]@{
    phase           = '0.5'
    purpose         = 'Classic ProcessESFileSQL / ProcessTSFileSQL full cmd circular coverage'
    submitter_hint  = $Submitter
    es_inbox        = 'D:\updates\ESFiles\RelInbox'
    ts_inbox        = 'D:\updates\TSFiles\RelInbox (or clean temp RelInbox)'
    es_site         = '=P05ES1'
    ts_sites        = @('Q9P501', 'Q9P502')
    run_order_es    = @('p05es_01_add', 'p05es_02_n', 'p05es_03_u', 'p05es_04_b', 'p05es_05_del')
    run_order_ts    = @('p05ts_01_add', 'p05ts_02_n', 'p05ts_03_u', 'p05ts_04_b', 'p05ts_05_del')
    cmds_covered    = @('A', 'N', 'U', 'B', 'D')
    es_row_types    = @('TE', 'TD', 'SK', 'SD', 'AK', 'AT', 'AR', 'AS', 'ZK', 'CK', 'CT', 'CR')
    ts_row_types    = @('TT', 'SK', 'SD', 'AK', 'AQ', 'AO', 'CK', 'CT', 'CR', 'CQ', 'CO')
    zk_cmd_field    = 3
    notes           = @(
        'Do not use seq10 MeUpdate fixtures for classic usp_ES* jobs.',
        'phase0es1_* used ZK,A,N,N which sets cmd_azim=N (field 3); Phase 0.5 uses ZK,N,{cmd},N.',
        'Blank (B) is validate-legal; update may no-op — still included for coverage.',
        'optional/ LK files are separate and rename the ES location PK.'
    )
}
$manPath = Join-Path $OutRoot 'manifest.json'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manPath -Encoding UTF8
Write-Host "Wrote $manPath"
Write-Host 'Phase 0.5 fixtures ready.'
