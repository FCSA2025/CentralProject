/*
================================================================================
micsprod - ES procedure minor fixes (Select harden + Import dbo)
================================================================================
Run in SSMS against the micsprod database on the target instance.

Creates/replaces (DROP IF EXISTS then CREATE):
  usp_ESSelect, usp_ESImport

LK / Update / UpdateLK on prod are already present - not changed here.
================================================================================
*/
USE micsprod;
GO

-- ========== usp_ESSelect.sql ==========
IF OBJECT_ID(N'dbo.usp_ESSelect', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_ESSelect;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE PROCEDURE [dbo].[usp_ESSelect] (@p_Directory varchar(510), @p_Username varchar(125), @p_FileNameLoaded varchar(510) OUTPUT)
AS

/*
We expect this procedure to only executed by SQL job
There should be only one active working file
Here we want to select a file to load next and place an entry in the t_ProcessingFIlesListES.
We want to output the name of the file loaded.
We want to take the directory searched as an input.
We need to populate the username here as well so we know who's file this is.
*/

BEGIN

	DECLARE @Cmd varchar(2012)
	DECLARE @WorkingFilesCount tinyint
	DECLARE @UnderscoreAt int

	SELECT @WorkingFilesCount = isNULL(count(*),0) from t_ProcessingFilesListES where ActiveWorkingFileYN = 'Y'

	DECLARE @rawfilestable table (ID int IDENTITY, FileName varchar(100))
	-- Restrict to this folder only (dir path *.txt also lists the SQL process current directory).
	SET @Cmd = 'dir "' + @p_Directory + '\*.txt" /A:-D /O:D /b'

	INSERT INTO @rawfilestable EXEC xp_cmdshell @Cmd

	DELETE FROM @rawfilestable
	WHERE FileName in ('NULL', 'File Not Found') or FileName is NULL
	or FileName LIKE '%cannot find%'
	or FileName LIKE '%Access is denied%'
	or FileName LIKE '%The system cannot find%'
	or filename in ( select distinct OriginalFileName from t_ProcessingFilesListES )

	DELETE FROM @rawfilestable
	WHERE FileName not in (Select top 1 filename from @rawfilestable order by ID ASC)

	DECLARE @RawFileCount tinyint
	SELECT @RawFileCount = isNULL(count(*),0) from @rawfilestable

	SELECT @p_FileNameLoaded = MAX(FileName) from @rawfilestable
	IF @WorkingFilesCount != 0
	BEGIN
		SET @p_FileNameLoaded = NULL
	END

	SET @UnderscoreAt = CASE WHEN @p_FileNameLoaded IS NULL THEN 0 ELSE charindex('_', @p_FileNameLoaded) END

	IF @@Error = 0 and @WorkingFilesCount = 0 and @RawFileCount = 1 and len(@p_FileNameLoaded) > 0 and @UnderscoreAt > 1
	BEGIN
		SET @p_Username = left(@p_FileNameLoaded, @UnderscoreAt - 1)

		INSERT INTO t_ProcessingFilesListES (OriginalFileName, Username, SelectedYN, ActiveWorkingFileYN)
		VALUES ( @p_FileNameLoaded, @p_Username, 'Y', 'Y')
	END
	ELSE IF @RawFileCount = 1 and @UnderscoreAt < 2
	BEGIN
		SET @p_FileNameLoaded = NULL
	END
END
GO

ALTER AUTHORIZATION ON [dbo].[usp_ESSelect] TO SCHEMA OWNER;
GO

-- ========== usp_ESImport.sql ==========
IF OBJECT_ID(N'dbo.usp_ESImport', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_ESImport;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE PROCEDURE [dbo].[usp_ESImport] (@p_Filename varchar(150), @p_username varchar(150) = 'FCSA') AS

/*
Here we want to clean data from the RAW column into the WORKING column and then from the WORKING column into all specified columns.
We need some error checking in here, if we have no file we need to exit
This could be an error or it could be empty.

Here we set the RowDestination and SiteNumber columns to aid in analysis later on.

*/

BEGIN
	DECLARE @StartLineNumber INT
	DECLARE @EndLineNumber INT

	SELECT @StartLineNumber = MIN(LineNumber), @EndLineNumber = MAX(LineNumber) 
	FROM t_ESLoadRaw
	WHERE  OriginalFileName = @p_FileName


--This script deletes rows from the 't_ESLoadRaw' table based on specific condition, filtering out undesired data.
DELETE FROM t_ESLoadRaw WHERE RAW LIKE '*%' 
---------------------------------------

--We need some values to put in mdate and mtime if none come in with the file.
DECLARE @MonthNow char(2) = rtrim(ltrim(datepart(MONTH, getdate())))
IF @MonthNow < 10
BEGIN 
	SET @MonthNow = '0' +  @MonthNow
END

DECLARE @DayNow char(2) = rtrim(ltrim(datepart(dd,getdate())))
IF @DayNow < 10
BEGIN
	SET @DayNow = '0' + @DayNow
END

DECLARE @MinuteNow char(2) = datepart(minute,getdate())
IF @MinuteNow < 10
BEGIN
	SET @MinuteNow = '0' + @MinuteNow
END

DECLARE @SecondNow char(2) = datepart(ss,getdate())
If @SecondNow < 10
BEGIN
	SET @SecondNow = '0' + @SecondNow
END

DECLARE @MdateNow char(10) = CAST(datepart(yyyy,getdate()) AS char(4)) + '.' + @MonthNow + '.' + @DayNow
DECLARE @MtimeNow char(5) = @MinuteNow + ':' + @SecondNow

--Updating the row destination base on the row type
UPDATE t_ESLoadRaw
SET RowDestination = 'chan', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('CK','CT','CR') AND OriginalFileName = @p_Filename and @p_username = Username

UPDATE t_ESLoadRaw
SET RowDestination = 'ante', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('AK','AT','AR','AS') AND OriginalFileName = @p_Filename and @p_username = Username

UPDATE t_ESLoadRaw
SET RowDestination = 'site', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('SK', 'SD') AND OriginalFileName = @p_Filename and @p_username = Username

UPDATE t_ESLoadRaw
SET RowDestination = 'azim', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('ZK') AND OriginalFileName = @p_Filename and @p_username = Username

UPDATE t_ESLoadRaw
SET RowDestination = 'title', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('TE', 'TD') AND OriginalFileName = @p_Filename and @p_username = Username

----This handles the super rare LK command that changes the location name.
UPDATE t_ESLoadRaw
SET RowDestination = 'location', RowType = LEFT(WORKING,2)
WHERE LEFT(WORKING,2) IN ('LK') AND OriginalFileName = @p_Filename and @p_username = Username


--===================================  Site Number Set Start
--DECLARE @p_Filename varchar(125) = 'fwmda_2510210944_pdfs25f.txt'
--DECLARE @p_username varchar(125) = 'fwmda'
DECLARE @CurrentSiteNumber int = 0 --0 Is an error flag 
DECLARE @CurrentLineNumber int
DECLARE @RowType char(2) = 'HH' --Error flag.

DECLARE site_cur CURSOR FOR Select LineNumber, RowType 
FROM [dbo].[t_ESLoadRaw]
  Where OriginalFileName = @p_Filename
  and @p_username = Username
  Order By LineNumber Asc

OPEN site_cur
FETCH NEXT FROM site_cur INTO @CurrentLineNumber,@RowType

WHILE @@FETCH_STATUS = 0 
BEGIN
	
	--If SK increment @CurrentSiteNumber 
	If @RowType = 'SK'
	BEGIN
		SET @CurrentSiteNumber = @CurrentSiteNumber + 1
	END

	--In all cases set site number =  @sITEnUMBER 
	UPDATE t_ESLoadRaw
	SET SiteNumber = @CurrentSiteNumber
	Where LineNumber = @CurrentLineNumber
	AND OriginalFileName = @p_Filename and @p_username = Username

	--Select @CurrentLineNumber,@RowType, @CurrentSiteNumber

	FETCH NEXT FROM site_cur INTO @CurrentLineNumber,@RowType
END

CLOSE site_cur
DEALLOCATE site_cur

--==================================== Site Number Set End





----Updates the rows start with CK, CT, CR (chan)
----Updates the rows start with CK 
UPDATE t_ESLoadRaw
SET	cmd_chan = subquery.cmd_chan,
	recstat_chan = subquery.recstat_chan,
	location_chan = subquery.location_chan,
	call1_chan = subquery.call1_chan,
	chid = subquery.chid,
	notc = subquery.notc,
	mdate_chan = subquery.mdate_chan,
	mtime_chan = subquery.mtime_chan		 
FROM t_ESLoadRaw
JOIN (
SELECT
	LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS cmd_chan,
	dbo.parse_working_column(WORKING, ',', 3) AS recstat_chan,
	dbo.parse_working_column(WORKING, ',', 4) AS location_chan,
	dbo.parse_working_column(WORKING, ',', 5) AS call1_chan,
	dbo.parse_working_column(WORKING, ',', 6) AS chid,
	dbo.parse_working_column(WORKING, ',', 7) AS notc,
	dbo.parse_working_column(WORKING, ',', 8) AS mdate_chan,	
	dbo.parse_working_column(WORKING, ',', 9) AS mtime_chan
FROM t_ESLoadRaw
WHERE WORKING LIKE 'CK,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


----Updates the rows start with CT 
UPDATE t_ESLoadRaw
SET	freqtx = subquery.freqtx,
	poltx = subquery.poltx,
	maxtxpower = subquery.maxtxpower,
	pwrtx = subquery.pwrtx,
	p4khz = subquery.p4khz,
	eqpttx = subquery.eqpttx,
	traftx = subquery.traftx,
	stattx = subquery.stattx,
	srvctx = subquery.srvctx,
	feetx = subquery.feetx	
FROM t_ESLoadRaw
JOIN (
SELECT 
    LineNumber,		
	dbo.parse_working_column(WORKING, ',', 2) AS freqtx,
	dbo.parse_working_column(WORKING, ',', 3) AS poltx,
	dbo.parse_working_column(WORKING, ',', 4) AS maxtxpower,
	dbo.parse_working_column(WORKING, ',', 5) AS pwrtx,
	dbo.parse_working_column(WORKING, ',', 6) AS p4khz,
	dbo.parse_working_column(WORKING, ',', 7) AS eqpttx,
	dbo.parse_working_column(WORKING, ',', 8) AS traftx,
	dbo.parse_working_column(WORKING, ',', 9) AS stattx,
	dbo.parse_working_column(WORKING, ',', 10) AS srvctx,
	dbo.parse_working_column(WORKING, ',', 11) AS feetx	
FROM t_ESLoadRaw
WHERE WORKING LIKE 'CT,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


----Updates the rows start with CR 
UPDATE t_ESLoadRaw
SET	freqrx = subquery.freqrx,
	polrx = subquery.polrx,
	pwrrx = subquery.pwrrx,
	eqptrx = subquery.eqptrx,
	trafrx = subquery.trafrx,
	statrx = subquery.statrx,
	i20 = subquery.i20,
	it01 = subquery.it01,
	ip01 = subquery.ip01,
	feerx = subquery.feerx,                          
	srvcrx = subquery.srvcrx
FROM t_ESLoadRaw
JOIN (
SELECT 
    LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS freqrx,
	dbo.parse_working_column(WORKING, ',', 3) AS polrx,
	dbo.parse_working_column(WORKING, ',', 4) AS pwrrx,
	dbo.parse_working_column(WORKING, ',', 5) AS eqptrx,
	dbo.parse_working_column(WORKING, ',', 6) AS trafrx,		
	dbo.parse_working_column(WORKING, ',', 7) AS i20,
	dbo.parse_working_column(WORKING, ',', 8) AS it01,
	dbo.parse_working_column(WORKING, ',', 9) AS ip01,
	dbo.parse_working_column(WORKING, ',', 10) AS statrx,
	dbo.parse_working_column(WORKING, ',', 11) AS srvcrx,
	dbo.parse_working_column(WORKING, ',', 12) AS feerx   				
FROM t_ESLoadRaw
WHERE WORKING LIKE 'CR,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber
------------------------------------------------------------------------------------------End of Chan

----Updates the rows start with AK, AT, AR, AS (Ante)
----Updates the rows start with AK 
UPDATE t_ESLoadRaw
SET	cmd_ante = subquery.cmd_ante,
	recstat_ante = subquery.recstat_ante,
    location_ante = subquery.location_ante,
	call1_ante = subquery.call1_ante,
	licence = subquery.licence,
	stata = subquery.stata,
	nota = subquery.nota,
	antref = subquery.antref,
	mdate_ante = subquery.mdate_ante,
	mtime_ante = subquery.mtime_ante	                    
FROM t_ESLoadRaw
JOIN (
SELECT 
    LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS cmd_ante,
	dbo.parse_working_column(WORKING, ',', 3) AS recstat_ante,
    dbo.parse_working_column(WORKING, ',', 4) AS location_ante,
	dbo.parse_working_column(WORKING, ',', 5) AS call1_ante,
	dbo.parse_working_column(WORKING, ',', 6) AS licence,
	dbo.parse_working_column(WORKING, ',', 7) AS stata,
	dbo.parse_working_column(WORKING, ',', 8) AS nota,
	dbo.parse_working_column(WORKING, ',', 9) AS antref,
	dbo.parse_working_column(WORKING, ',', 10) AS mdate_ante,
	dbo.parse_working_column(WORKING, ',', 11) AS mtime_ante  --try it with sample2!!
FROM t_ESLoadRaw
WHERE WORKING LIKE 'AK,%'  
AND OriginalFileName = @p_FileName
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


----Updates the rows start with AT
UPDATE t_ESLoadRaw
SET	txband = subquery.txband,
	acodetx = subquery.acodetx,
	afslt = subquery.afslt,
	txhgmax = subquery.txhgmax,
	txpre = subquery.txpre,                         
	rxtro = subquery.txtro,
	aht = subquery.aht,
	az = subquery.az,
	el = subquery.el         
FROM t_ESLoadRaw
JOIN (
SELECT 
    LineNumber,	
	dbo.parse_working_column(WORKING, ',', 2) AS txband,
	dbo.parse_working_column(WORKING, ',', 3) AS acodetx,
	dbo.parse_working_column(WORKING, ',', 4) AS afslt,
	dbo.parse_working_column(WORKING, ',', 5) AS txhgmax,
	dbo.parse_working_column(WORKING, ',', 6) AS txpre,
	dbo.parse_working_column(WORKING, ',', 7) AS txtro,
	dbo.parse_working_column(WORKING, ',', 8) AS aht,
	dbo.parse_working_column(WORKING, ',', 9) AS az,
	dbo.parse_working_column(WORKING, ',', 10) AS el
FROM t_ESLoadRaw
WHERE WORKING LIKE 'AT,%'  
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


----Updates the rows start with AR
UPDATE t_ESLoadRaw
SET	rxband = subquery.rxband,
	acoderx = subquery.acoderx,
	afslr = subquery.afslr,
	rxhgmax = subquery.rxhgmax,
	rxpre = subquery.rxpre,	
	txtro = subquery.rxtro,	
	g_t = subquery.g_t,
	lnat = subquery.lnat	
FROM t_ESLoadRaw
JOIN (
SELECT 
    LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS rxband,		
	dbo.parse_working_column(WORKING, ',', 3) AS acoderx,
	dbo.parse_working_column(WORKING, ',', 4) AS afslr,		
	dbo.parse_working_column(WORKING, ',', 5) AS rxhgmax,
	dbo.parse_working_column(WORKING, ',', 6) AS rxpre,		
	dbo.parse_working_column(WORKING, ',', 7) AS rxtro,
	dbo.parse_working_column(WORKING, ',', 8) AS g_t,
	dbo.parse_working_column(WORKING, ',', 9) AS lnat
FROM t_ESLoadRaw
WHERE WORKING LIKE 'AR,%'  
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber	

	
----Updates the rows start with AS	
UPDATE t_ESLoadRaw
SET	satname = subquery.satname,		
	op2 = subquery.op2,
	orbit = subquery.orbit,
	satlong = cast(LEFT(subquery.satlong, LEN(subquery.satlong) - 1) as real),
	satlongs = (SELECT SUBSTRING(subquery.satlongs, LEN(subquery.satlong) ,1)),
	sarc1 = subquery.sarc1,
	sarc2 = subquery.sarc2      
FROM t_ESLoadRaw
JOIN (
SELECT 
    LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS satname,
	dbo.parse_working_column(WORKING, ',', 3) AS op2,
	dbo.parse_working_column(WORKING, ',', 4) AS orbit,
	dbo.parse_working_column(WORKING, ',', 5) AS satlong,
	dbo.parse_working_column(WORKING, ',', 5) AS satlongs,
	dbo.parse_working_column(WORKING, ',', 6) AS sarc1,
	dbo.parse_working_column(WORKING, ',', 7) AS sarc2
FROM t_ESLoadRaw
WHERE WORKING LIKE 'AS,%'  
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


--Update the rows start with SD and need coordinate conversion from degree to second(INT) 
--We need to change the data type REAL to INT 
UPDATE t_ESLoadRaw
SET satlongit = CAST(satlong * 3600 * 100 AS INT)
------------------------------------------------------------------------------------------End of Ante

----Updates the rows start with SK, SD (Site)
----Updates the rows start with SK 
----We get nulls in here sometimes....
-------Confirmed sometimes we get NULL values even when the update statement selection would output rows!!!
---------We need a try/catch block in here, the statement sometimes errors off for a particular value, "String or binary data would be truncated!"
---------Maybe a statement to just grab the first X chars for each columns o we don't error off?  When we limited the site name to 15 chars it worked.
UPDATE t_ESLoadRaw
SET cmd_site = subquery.cmd_site,
	recstat_site = subquery.recstat_site,
	location_site = subquery.location_site,
	name_site = left(subquery.name_site,15), ---These can come in too long from ISED.
	prov = subquery.prov,
	oper = subquery.oper,
	oprtyp = subquery.oprtyp,
	mdate_site = subquery.mdate_site,
	mtime_site = subquery.mtime_site
FROM t_ESLoadRaw
JOIN (
SELECT
	LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS cmd_site,
	dbo.parse_working_column(WORKING, ',', 3) AS recstat_site,
	dbo.parse_working_column(WORKING, ',', 4) AS location_site,
	dbo.parse_working_column(WORKING, ',', 5) AS name_site,
	dbo.parse_working_column(WORKING, ',', 6) AS prov,
	dbo.parse_working_column(WORKING, ',', 7) AS oper,
	dbo.parse_working_column(WORKING, ',', 8) AS oprtyp,
	dbo.parse_working_column(WORKING, ',', 9) AS mdate_site,
	dbo.parse_working_column(WORKING, ',', 10) AS mtime_site
FROM t_ESLoadRaw
WHERE WORKING LIKE 'SK,%' 
AND OriginalFileName = @p_FileName
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


----Updates the rows start with SD 
UPDATE t_ESLoadRaw
SET strlatit = (SELECT SUBSTRING(subquery.strlatit, 1, LEN(subquery.strlatit)-1)),
	strlatits = (SELECT SUBSTRING(subquery.strlatits, LEN(subquery.strlatit), 1)),
	strlongit = (SELECT SUBSTRING(subquery.strlongit, 1, LEN(subquery.strlongit)-1)),
	strlongits = (SELECT SUBSTRING(subquery.strlongits, LEN(subquery.strlongit), 1)),
	grnd = subquery.grnd,
	radio = subquery.radio,
	rain = subquery.rain,	
	stats = subquery.stats,
	nots = subquery.nots,
	reg = subquery.reg,
	sdate = subquery.sdate
FROM t_ESLoadRaw
JOIN (
SELECT
	LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS strlatit,
	dbo.parse_working_column(WORKING, ',', 2) AS strlatits,
	dbo.parse_working_column(WORKING, ',', 3) AS strlongit,
	dbo.parse_working_column(WORKING, ',', 3) AS strlongits,
	dbo.parse_working_column(WORKING, ',', 4) AS grnd,
	dbo.parse_working_column(WORKING, ',', 5) AS radio,
	dbo.parse_working_column(WORKING, ',', 6) AS rain,	
	dbo.parse_working_column(WORKING, ',', 7) AS stats,
	dbo.parse_working_column(WORKING, ',', 8) AS nots,       	
	dbo.parse_working_column(WORKING, ',', 9) AS reg,
	dbo.parse_working_column(WORKING, ',', 10) AS sdate       
FROM t_ESLoadRaw
WHERE WORKING LIKE 'SD,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber


--Update the rows start with SD and need coordinate conversion from degree to second(INT)
UPDATE t_ESLoadRaw
SET longit =
    (CAST(SUBSTRING(strlongit, 1, CHARINDEX('-', strlongit) - 1) AS INT) * 3600  * 100 + -- Hours to Hundredths of Second
    CAST(SUBSTRING(strlongit, CHARINDEX('-', strlongit) + 1, 2) AS INT) * 60  * 100 + -- Minutes to Hundredths of Second
    CAST(SUBSTRING(strlongit, CHARINDEX('-', strlongit, CHARINDEX('-', strlongit) + 1) + 1, LEN(strlongit)) AS DECIMAL(10, 2))* 100),
	latit = 
	(CAST(SUBSTRING(strlatit, 1, CHARINDEX('-', strlatit) - 1) AS INT) * 3600  * 100 + -- Hours to Hundredths of Second
    CAST(SUBSTRING(strlatit, CHARINDEX('-', strlatit) + 1, 2) AS INT) * 60  * 100 + -- Minutes to Hundredths Second
    CAST(SUBSTRING(strlatit, CHARINDEX('-', strlatit, CHARINDEX('-', strlatit) + 1) + 1, LEN(strlatit)) AS DECIMAL(10, 2))* 100)
WHERE WORKING LIKE 'SD,%' 
------------------------------------------------------------------------------------------End of Site

----Updates the rows start with ZK (azim) 
UPDATE t_ESLoadRaw
SET cmd_azim = subquery.cmd_azim,
	recstat_azim = subquery.recstat_azim,
	location_azim = subquery.location_azim,
	call1_azim = subquery.call1_azim,
	azim = subquery.azim,
	elev = subquery.elev,
	dist = subquery.dist,
	loss = subquery.loss,
	mdate_azim = subquery. mdate_azim,
	mtime_azim = subquery.mtime_azim
FROM t_ESLoadRaw
JOIN (
SELECT
	LineNumber,
	--dbo.parse_working_column(WORKING, ',', 2) AS ???????????????????????????????????????????????????????????????????????????,
	dbo.parse_working_column(WORKING, ',', 3) AS cmd_azim,	
	dbo.parse_working_column(WORKING, ',', 4) AS recstat_azim,
	dbo.parse_working_column(WORKING, ',', 5) AS location_azim,
	dbo.parse_working_column(WORKING, ',', 6) AS call1_azim,
	dbo.parse_working_column(WORKING, ',', 7) AS azim,
	dbo.parse_working_column(WORKING, ',', 8) AS elev,
	dbo.parse_working_column(WORKING, ',', 9) AS dist,
	dbo.parse_working_column(WORKING, ',', 10) AS loss,
	dbo.parse_working_column(WORKING, ',', 11) AS mdate_azim,
	dbo.parse_working_column(WORKING, ',', 12) AS mtime_azim

FROM t_ESLoadRaw
WHERE WORKING LIKE 'ZK,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber
------------------------------------------------------------------------------------------End of Azim
--Updates the rows start with TE, TD (titl)
----Updates the rows start with TE 
UPDATE t_ESLoadRaw
SET cmd_title = subquery.cmd_title,
	name = subquery.name,
	source = subquery.source,
	mdate_title = subquery.mdate_title,
	mtime_title = subquery.mtime_title		
FROM t_ESLoadRaw
JOIN (
SELECT
    LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS cmd_title,
	dbo.parse_working_column(WORKING, ',', 3) AS name,
	dbo.parse_working_column(WORKING, ',', 4) AS source,
	dbo.parse_working_column(WORKING, ',', 5) mdate_title,
	dbo.parse_working_column(WORKING, ',', 6) AS mtime_title
FROM t_ESLoadRaw
WHERE WORKING LIKE 'TE,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber

----Updates the rows start with TD
UPDATE t_ESLoadRaw
SET descr = subquery.descr	
FROM t_ESLoadRaw
JOIN (
SELECT
    LineNumber,
	dbo.parse_working_column(WORKING, ',', 2) AS descr
FROM t_ESLoadRaw
WHERE WORKING LIKE 'TD,%' 
) AS subquery ON t_ESLoadRaw.LineNumber = subquery.LineNumber

------------------------------------------------------------------------------------------End of Title

----Update blank or null mdate and mtime records.
UPDATE t_ESLoadRaw
SET mdate_ante = @MdateNow
Where mdate_ante is NULL OR len(Mdate_Ante) < 1

UPDATE t_ESLoadRaw
SET mdate_azim = @MdateNow
Where mdate_azim is NULL OR len(Mdate_azim) < 1

UPDATE t_ESLoadRaw
SET mdate_chan = @MdateNow
Where mdate_chan is NULL OR len(Mdate_chan) < 1

UPDATE t_ESLoadRaw
SET mdate_site = @MdateNow
Where mdate_site is NULL OR len(mdate_site) < 1

UPDATE t_ESLoadRaw
SET mtime_ante = @mtimeNow
Where mtime_ante is NULL OR len(mtime_Ante) < 1

UPDATE t_ESLoadRaw
SET mtime_azim = @mtimeNow
Where mtime_azim is NULL OR len(mtime_azim) < 1

UPDATE t_ESLoadRaw
SET mtime_chan = @mtimeNow
Where mtime_chan is NULL OR len(mtime_chan) < 1

UPDATE t_ESLoadRaw
SET Mtime_site = @mtimeNow
Where mtime_site is NULL OR len(mtime_site) < 1


--Check for Errors   | Raw Insertion Error0
	IF @@ERROR != 0
	BEGIN
		UPDATE t_ProcessingFilesListES 
		SET ErrorYN = 'Y', ImportedYN = 'Y'
		Where OriginalFileName = @p_FileName

		UPDATE t_ESLoadRaw 
		SET ErrorList = ErrorList +  '| Insertion Error ' + cast(@@ERROR as Varchar(500))
		Where OriginalFileName = @p_FileName
	END
	ELSE
	BEGIN
		UPDATE t_ProcessingFilesListES
		SET ImportedYN = 'Y'
		Where OriginalFileName = @p_FileName
	END --Else

END --Proc
GO

ALTER AUTHORIZATION ON [dbo].[usp_ESImport] TO SCHEMA OWNER;
GO

