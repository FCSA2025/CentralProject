#Requires -Version 5.1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path $PSScriptRoot -Parent
$Diff = Join-Path $Root 'tmp-tsjob\es-proc-diff'
$OutFile = Join-Path $Root 'docs\remicsdev\sql\es-tsql-sync\remicsdev\usp_ESUpdate.sql'
$InvokeSql = Join-Path $PSScriptRoot 'Invoke-RemicsDevSql.ps1'

$upd = Get-Content -LiteralPath (Join-Path $Diff 'remicsdev-usp_ESUpdate.txt') -Raw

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

If Len(@month) < 2
BEGIN
	SET @Month = '0' + @month
END

If Len(@Day) < 2
BEGIN
	SET @Day = '0' + @Day
END

If Len(@Hour) < 2
BEGIN
	SET @Hour = '0' + @Hour
END

If Len(@Minute) < 2
BEGIN
	SET @Minute = '0' + @Minute
END

SET @Mdate = cast(datepart(yyyy,@now) as char(4)) + '.' + @Month + '.' + @Day
SET @Mtime = @Hour + ':' + @Minute


DECLARE getByIDCursor CURSOR FOR
"@

if (-not $upd.Contains($oldEarly)) { throw 'early marker missing' }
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
if (-not $upd.Contains($updMarker)) { throw 'EXEC marker missing' }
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

if (-not $upd.Contains($lateDup)) { throw 'late block missing' }
$upd = $upd.Replace($lateDup, $lateNew)

$wrap = @"
IF OBJECT_ID(N'dbo.usp_ESUpdate', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_ESUpdate;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
$($upd.TrimEnd())
GO

ALTER AUTHORIZATION ON [dbo].[usp_ESUpdate] TO SCHEMA OWNER;
GO
"@

Set-Content -LiteralPath $OutFile -Value $wrap -Encoding UTF8
Write-Host "Wrote $OutFile"

Write-Host '=== Deploying usp_ESUpdate ==='
& $InvokeSql -Database remicsdev -InputFile $OutFile
& $InvokeSql -Database remicsdev -Query "SELECT name FROM sys.procedures WHERE name = 'usp_ESUpdate'"
