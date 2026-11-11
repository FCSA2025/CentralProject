$ErrorActionPreference = 'Stop'
$sqlcmd = 'C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE'
$server = 'EC2AMAZ-9DKDM82\REMICS_DEV'
$outDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Emit-Inserts {
    param([string]$Name, [string]$Query)
    $path = Join-Path $outDir ("_gen-" + $Name + ".sql")
    & $sqlcmd -S $server -d remicsimport -E -y 4000 -w 8000 -h-1 -Q $Query -o $path
    if ($LASTEXITCODE -ne 0) { throw "sqlcmd failed for $Name" }
    $lines = @(Get-Content $path | ForEach-Object { $_.TrimEnd() } | Where-Object { $_.StartsWith('INSERT ') })
    $bad = @($lines | Where-Object { -not $_.EndsWith(');') })
    if ($bad.Count -gt 0) { throw "$Name has $($bad.Count) truncated lines. First: $($bad[0])" }
    return $lines
}

function CharSql([string]$col, [int]$len) {
    return "CASE WHEN $col IS NULL THEN 'NULL' ELSE 'CAST(' + CONVERT(varchar(80), CAST($col AS varbinary($len)), 1) + ' AS char($len))' END"
}
function RealSql([string]$col) {
    return "CASE WHEN $col IS NULL THEN 'NULL' ELSE CONVERT(varchar(40), $col, 2) END"
}
function FloatSql([string]$col) {
    return "CASE WHEN $col IS NULL THEN 'NULL' ELSE CONVERT(varchar(40), $col, 3) END"
}
function IntSql([string]$col) {
    return "CASE WHEN $col IS NULL THEN 'NULL' ELSE CAST($col AS varchar(12)) END"
}

$site = @"
SET NOCOUNT ON;
SELECT 'INSERT INTO #site VALUES ('
+ $(CharSql 'location' 10) + ',' + $(CharSql 'name' 16) + ',' + $(CharSql 'prov' 2) + ',' + $(CharSql 'oper' 6) + ','
+ $(IntSql 'latit') + ',' + $(IntSql 'longit') + ',' + $(RealSql 'grnd') + ',' + $(CharSql 'radio' 2) + ','
+ $(IntSql 'rain') + ',' + $(CharSql 'sdate' 10) + ',' + $(CharSql 'stats' 1) + ',' + $(CharSql 'nots' 4) + ','
+ $(CharSql 'oprtyp' 2) + ',' + $(CharSql 'reg' 2)
+ ');'
FROM import.fe_isedespdfS26C_site
ORDER BY location;
"@

$ante = @"
SET NOCOUNT ON;
SELECT 'INSERT INTO #ante VALUES ('
+ $(CharSql 'location' 10) + ',' + $(CharSql 'call1' 9) + ',' + $(CharSql 'txband' 4) + ',' + $(CharSql 'rxband' 4) + ','
+ $(CharSql 'acodetx' 12) + ',' + $(CharSql 'acoderx' 12) + ','
+ $(RealSql 'g_t') + ',' + $(RealSql 'lnat') + ',' + $(RealSql 'aht') + ',' + $(RealSql 'afslt') + ',' + $(RealSql 'afslr') + ','
+ $(RealSql 'txhgmax') + ',' + $(RealSql 'rxhgmax') + ',' + $(IntSql 'satlongit') + ',' + $(RealSql 'satlong') + ',' + $(CharSql 'satlongs' 1) + ','
+ $(RealSql 'az') + ',' + $(RealSql 'el') + ',' + $(RealSql 'sarc1') + ',' + $(RealSql 'sarc2') + ','
+ $(RealSql 'rxpre') + ',' + $(RealSql 'txpre') + ',' + $(RealSql 'rxtro') + ',' + $(RealSql 'txtro') + ','
+ $(CharSql 'licence' 13) + ',' + $(CharSql 'satname' 16) + ',' + $(CharSql 'stata' 1) + ',' + $(CharSql 'nota' 4) + ','
+ $(CharSql 'op2' 2) + ',' + $(IntSql 'antref') + ',' + $(CharSql 'orbit' 2)
+ ');'
FROM import.fe_isedespdfS26C_ante
ORDER BY location, call1;
"@

$azim = @"
SET NOCOUNT ON;
SELECT 'INSERT INTO #azim VALUES ('
+ $(CharSql 'location' 10) + ',' + $(CharSql 'call1' 9) + ','
+ $(RealSql 'azim') + ',' + $(RealSql 'elev') + ',' + $(RealSql 'dist') + ',' + $(RealSql 'loss')
+ ');'
FROM import.fe_isedespdfS26C_azim
ORDER BY location, call1, azim;
"@

$chan = @"
SET NOCOUNT ON;
SELECT 'INSERT INTO #chan VALUES ('
+ $(CharSql 'location' 10) + ',' + $(CharSql 'call1' 9) + ',' + $(CharSql 'chid' 4) + ','
+ $(FloatSql 'freqtx') + ',' + $(CharSql 'poltx' 1) + ',' + $(RealSql 'maxtxpower') + ',' + $(RealSql 'pwrtx') + ',' + $(RealSql 'p4khz') + ','
+ $(CharSql 'eqpttx' 8) + ',' + $(CharSql 'traftx' 6) + ',' + $(CharSql 'stattx' 1) + ',' + $(CharSql 'feetx' 2) + ','
+ $(FloatSql 'freqrx') + ',' + $(CharSql 'polrx' 1) + ',' + $(RealSql 'pwrrx') + ','
+ $(CharSql 'eqptrx' 8) + ',' + $(CharSql 'trafrx' 6) + ',' + $(CharSql 'statrx' 1) + ','
+ $(RealSql 'i20') + ',' + $(RealSql 'it01') + ',' + $(RealSql 'ip01') + ',' + $(CharSql 'feerx' 2) + ',' + $(CharSql 'notc' 4) + ','
+ $(CharSql 'srvctx' 6) + ',' + $(CharSql 'srvcrx' 6)
+ ');'
FROM import.fe_isedespdfS26C_chan
ORDER BY location, call1, chid;
"@

$siteLines = Emit-Inserts 'site' $site
$anteLines = Emit-Inserts 'ante' $ante
$azimLines = Emit-Inserts 'azim' $azim
$chanLines = Emit-Inserts 'chan' $chan
"site=$($siteLines.Count) ante=$($anteLines.Count) azim=$($azimLines.Count) chan=$($chanLines.Count)"

$dest = Join-Path $outDir 'S26C-micsprod-es-sync.sql'
$header = Get-Content (Join-Path $outDir 'S26C-micsprod-es-sync.header.sql')
$footer = Get-Content (Join-Path $outDir 'S26C-micsprod-es-sync.footer.sql')
$all = @()
$all += $header
$all += ''
$all += $siteLines
$all += ''
$all += $anteLines
$all += ''
$all += $azimLines
$all += ''
$all += $chanLines
$all += ''
$all += $footer
Set-Content -Path $dest -Value $all -Encoding Ascii
"wrote $dest"
