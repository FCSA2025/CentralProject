#Requires -Version 5.1
<#
.SYNOPSIS
    Build remicsdev/micsprod ES T-SQL sync scripts from the last proc exports.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path $PSScriptRoot -Parent
$Diff = Join-Path $Root 'tmp-tsjob\es-proc-diff'
$Out = Join-Path $Root 'docs\remicsdev\sql\es-tsql-sync'

New-Item -ItemType Directory -Force -Path `
    (Join-Path $Out 'shared'), `
    (Join-Path $Out 'remicsdev'), `
    (Join-Path $Out 'micsprod') | Out-Null

function Wrap-CreateProc {
    param([string]$Body, [string]$ProcName)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("IF OBJECT_ID(N'dbo.$ProcName', N'P') IS NOT NULL")
    [void]$sb.AppendLine("    DROP PROCEDURE dbo.$ProcName;")
    [void]$sb.AppendLine('GO')
    [void]$sb.AppendLine('SET ANSI_NULLS ON;')
    [void]$sb.AppendLine('GO')
    [void]$sb.AppendLine('SET QUOTED_IDENTIFIER ON;')
    [void]$sb.AppendLine('GO')
    [void]$sb.AppendLine($Body.TrimEnd())
    [void]$sb.AppendLine('GO')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine("ALTER AUTHORIZATION ON [dbo].[$ProcName] TO SCHEMA OWNER;")
    [void]$sb.AppendLine('GO')
    return $sb.ToString()
}

function Get-Export([string]$Name) {
    $path = Join-Path $Diff $Name
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing export: $path" }
    return (Get-Content -LiteralPath $path -Raw)
}

# Shared: hardened Select + UpdateLK
$sel = Get-Export 'remicsdev-usp_ESSelect.txt'
Set-Content -LiteralPath (Join-Path $Out 'shared\usp_ESSelect.sql') -Value (Wrap-CreateProc $sel 'usp_ESSelect') -Encoding UTF8

$lk = Get-Export 'micsprod-usp_ESUpdateLK.txt'
Set-Content -LiteralPath (Join-Path $Out 'shared\usp_ESUpdateLK.sql') -Value (Wrap-CreateProc $lk 'usp_ESUpdateLK') -Encoding UTF8
Copy-Item (Join-Path $Out 'shared\usp_ESUpdateLK.sql') (Join-Path $Out 'remicsdev\usp_ESUpdateLK.sql') -Force
Copy-Item (Join-Path $Out 'shared\usp_ESSelect.sql') (Join-Path $Out 'micsprod\usp_ESSelect.sql') -Force
Copy-Item (Join-Path $Out 'shared\usp_ESSelect.sql') (Join-Path $Out 'remicsdev\usp_ESSelect.sql') -Force

# remicsdev Import: add LK RowDestination after title
$imp = Get-Export 'remicsdev-usp_ESImport.txt'
$titleBlock = @"
UPDATE t_ESLoadRaw
SET RowDestination = 'title', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('TE', 'TD') AND OriginalFileName = @p_Filename and @p_username = Username
"@
$lkImport = @"
UPDATE t_ESLoadRaw
SET RowDestination = 'title', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('TE', 'TD') AND OriginalFileName = @p_Filename and @p_username = Username

----This handles the super rare LK command that changes the location name.
UPDATE t_ESLoadRaw
SET RowDestination = 'location', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('LK') AND OriginalFileName = @p_Filename and @p_username = Username
"@
if (-not $imp.Contains($titleBlock)) { throw 'Import title block not found in remicsdev export' }
$imp2 = $imp.Replace($titleBlock, $lkImport)
Set-Content -LiteralPath (Join-Path $Out 'remicsdev\usp_ESImport.sql') -Value (Wrap-CreateProc $imp2 'usp_ESImport') -Encoding UTF8

# remicsdev Validate: accept LK like micsprod
$val = Get-Export 'remicsdev-usp_ESValidate.txt'
$val = $val.Replace(
    "'CK','CT','CR', 'AK','AT','AR','AS', 'SK', 'SD', 'ZK', 'TE', 'TD'",
    "'CK','CT','CR', 'AK','AT','AR','AS', 'SK', 'SD', 'ZK', 'TE', 'TD', 'LK'")
$val = $val.Replace(
    "('AK', 'AT', 'AR', 'AS','CK', 'CT', 'CR', 'SK', 'SD', 'ZK', 'TE', 'TD')",
    "('AK', 'AT', 'AR', 'AS','CK', 'CT', 'CR', 'SK', 'SD', 'ZK', 'TE', 'TD', 'LK')")
$val = $val.Replace(
    '| Operation code is invalid - must be A(Add), D(Delete), N(No change), U(Update), or B(Blank-Out)|',
    '| Operation code is invalid - must be A(Add), D(Delete), N(No change), U(Update), LK(Location Change) or B(Blank-Out)|')

if ($val -notmatch "SET @p_successYN = 'Y'") {
    $decl = "DECLARE @RowDestination varchar(15)"
    if (-not $val.Contains($decl)) { throw 'Validate DECLARE not found' }
    $val = $val.Replace($decl, "$decl`r`nSET @p_successYN = 'Y'  --Our default.")
}

$oldErr = @"
	UPDATE t_ESLoadRaw 
	SET ErrorList = ErrorList +  '| Validation Error ' + cast(@@ERROR as Varchar(500))
	Where OriginalFileName = @p_FileName AND Username = @p_username

END --IF
"@
$newErr = @"
	UPDATE t_ESLoadRaw 
	SET ErrorList = ErrorList +  '| Validation Error ' + cast(@@ERROR as Varchar(500))
	Where OriginalFileName = @p_FileName AND Username = @p_username

	SET @p_successYN = 'N'  --We had an error
END --IF
"@
if ($val.Contains($oldErr) -and ($val -notmatch "SET @p_successYN = 'N'  --We had an error")) {
    $val = $val.Replace($oldErr, $newErr)
}
Set-Content -LiteralPath (Join-Path $Out 'remicsdev\usp_ESValidate.sql') -Value (Wrap-CreateProc $val 'usp_ESValidate') -Encoding UTF8

# remicsdev Update: early mdate/mtime (from prod) + call usp_ESUpdateLK
$upd = Get-Export 'remicsdev-usp_ESUpdate.txt'
$oldEarly = @"
DECLARE @AK_cmd CHAR(1)
---------------------------------------------------------------------------------------------------------------------------------------------------------------

DECLARE getByIDCursor CURSOR FOR
"@
$early = @"
DECLARE @AK_cmd CHAR(1)
---------------------------------------------------------------------------------------------------------------------------------------------------------------

DECLARE @Now Datetime = getdate()
DECLARE @Month char(2) = cast(datepart(mm,@now) as char(2))
DECLARE @Day char(2) = cast(datepart(dd,@now) as char(2))
DECLARE @Hour char(2) = cast(datepart(hh,@now) as char(2))
DECLARE @Minute char(2) = cast(datepart(MINUTE, @now) as char(2))
DECLARE @mdate char(10)
DECLARE @mtime char(8)

If Len(@month) < 2 BEGIN SET @Month = '0' + @month END
If Len(@Day) < 2 BEGIN SET @Day = '0' + @Day END
If Len(@Hour) < 2 BEGIN SET @Hour = '0' + @Hour END
If Len(@Minute) < 2 BEGIN SET @Minute = '0' + @Minute END

SET @Mdate = cast(datepart(yyyy,@now) as char(4)) + '.' + @Month + '.' + @Day
SET @Mtime = @Hour + ':' + @Minute


DECLARE getByIDCursor CURSOR FOR
"@
if (-not $upd.Contains($oldEarly)) { throw 'Update early marker not found in remicsdev export' }
$upd = $upd.Replace($oldEarly, $early)

$updMarker = @"
--************************************************************************************

--We want to make sure there were no errors of any kind here.
"@
$updInsert = @"
--************************************************************************************

EXEC usp_ESUpdateLK @p_Filename, @p_username, @mdate, @mtime --Process LK records at the very end


--We want to make sure there were no errors of any kind here.
"@
if (-not $upd.Contains($updMarker)) { throw 'Update marker not found in remicsdev export' }
$upd = $upd.Replace($updMarker, $updInsert)

$lateDup = @"
--Here we need to catch empty mtimes and mdates the old UI crashes otherwise.
DECLARE @Now Datetime = getdate()
DECLARE @Month char(2) = cast(datepart(mm,@now) as char(2))
DECLARE @Day char(2) = cast(datepart(dd,@now) as char(2))
DECLARE @Hour char(2) = cast(datepart(hh,@now) as char(2))
DECLARE @Minute char(2) = cast(datepart(MINUTE, @now) as char(2))

--Fix Leading 0 issues
If Len(@month) < 2
BEGIN
	--Select @Month
	SET @Month = '0' + @month
	--Select @Month
END

If Len(@Day) < 2
BEGIN
	--Select @Day
	SET @Day = '0' + @Day
	--Select @Day
END

If Len(@Hour) < 2
BEGIN
	--Select @Hour
	SET @Hour = '0' + @Hour
	--Select @Hour
END

If Len(@Minute) < 2
BEGIN
	--Select @Minute
	SET @Minute = '0' + @Minute
	--Select @Minute
END


DECLARE @mdate char(10) = '2025.02.02'  --YYYY.MM.DD
DECLARE @mtime char(8) = '08:31'

SET @Mdate = cast(datepart(yyyy,@now) as char(4)) + '.' + @Month + '.' + @Day
SET @Mtime = @Hour + ':' + @Minute
"@
$lateNew = @"
--Here we need to catch empty mtimes and mdates the old UI crashes otherwise.
SET @Now = getdate()
SET @Month = cast(datepart(mm,@now) as char(2))
SET @Day = cast(datepart(dd,@now) as char(2))
SET @Hour = cast(datepart(hh,@now) as char(2))
SET @Minute = cast(datepart(MINUTE, @now) as char(2))

If Len(@month) < 2 SET @Month = '0' + @month
If Len(@Day) < 2 SET @Day = '0' + @Day
If Len(@Hour) < 2 SET @Hour = '0' + @Hour
If Len(@Minute) < 2 SET @Minute = '0' + @Minute

SET @Mdate = cast(datepart(yyyy,@now) as char(4)) + '.' + @Month + '.' + @Day
SET @Mtime = @Hour + ':' + @Minute
"@
if (-not $upd.Contains($lateDup)) { throw 'Update late block not found in remicsdev export' }
$upd = $upd.Replace($lateDup, $lateNew)
Set-Content -LiteralPath (Join-Path $Out 'remicsdev\usp_ESUpdate.sql') -Value (Wrap-CreateProc $upd 'usp_ESUpdate') -Encoding UTF8

# micsprod Import: only fix hard-coded database name (keep LK)
$pimp = Get-Export 'micsprod-usp_ESImport.txt'
$pimp2 = $pimp.Replace('[micsprod].[dbo].[t_ESLoadRaw]', '[dbo].[t_ESLoadRaw]')
Set-Content -LiteralPath (Join-Path $Out 'micsprod\usp_ESImport.sql') -Value (Wrap-CreateProc $pimp2 'usp_ESImport') -Encoding UTF8

Write-Host 'Generated:'
Get-ChildItem -Recurse $Out -File | ForEach-Object { $_.FullName.Substring($Root.Length + 1) }
