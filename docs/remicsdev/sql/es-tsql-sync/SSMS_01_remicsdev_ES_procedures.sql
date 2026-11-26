/*
================================================================================
remicsdev - ES T-SQL procedures (synced with prod + remicsdev Select/Import fixes)
================================================================================
Run in SSMS against: EC2AMAZ-9DKDM82\REMICS_DEV
Database context: remicsdev

Order: Select, UpdateLK, Import, Validate, Update

Creates/replaces (DROP IF EXISTS then CREATE):
  usp_ESSelect, usp_ESUpdateLK, usp_ESImport, usp_ESValidate, usp_ESUpdate

Does NOT change: usp_ESLoad, usp_ESComplete, usp_ESValidateSite
================================================================================
*/
USE remicsdev;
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

-- ========== usp_ESUpdateLK.sql ==========
IF OBJECT_ID(N'dbo.usp_ESUpdateLK', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_ESUpdateLK;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE PROCEDURE [dbo].[usp_ESUpdateLK] (@p_Filename varchar(150), @p_username varchar(150), @mdate char(10), @mtime char(8) )
AS
/*
This proc is updating the main table based on the rare row type LK which represents a location change.


*/
BEGIN	
-----Parameters
--DECLARE @p_Filename varchar(150)
--DECLARE @p_username varchar(150) = 'FCSA'
DECLARE @OriginalFileName varchar(125) = @p_Filename 
DECLARE @Username varchar(125) = @p_username
DECLARE @call1_chan char(9)
DECLARE @location_chan char(10)
DECLARE @chid char(4)
DECLARE @location_ante char(10)
DECLARE @call1_ante char(9)
DECLARE @location_site char(10)
DECLARE @location_azim char(10)
DECLARE @call1_azim char(9)
DECLARE @azim real
DECLARE @rowType Char(2)
DECLARE @cmdType char(1)
DECLARE @source char(4)
DECLARE @ErrorMessage VARCHAR(4000) 
DECLARE @ErrorSeverity INT = 16
DECLARE @ErrorState INT = 1
DECLARE @LineNumber INT
DECLARE @SK_location CHAR(10)
DECLARE @AK_location CHAR(10)
DECLARE @AK_call1 CHAR(9)
DECLARE @CK_location CHAR(10)
DECLARE @CK_call1 CHAR(9)
DECLARE @CK_chid CHAR(4)
DECLARE @ZK_location CHAR(10)
DECLARE @ZK_call1 CHAR(9)
DECLARE @ZK_azim REAL
DECLARE @ZK_cmd CHAR(1)
DECLARE @SK_cmd CHAR(1)
DECLARE @CK_cmd CHAR(1)
DECLARE @AK_cmd CHAR(1)
DECLARE @Now Datetime = getdate()
DECLARE @Month char(2) = cast(datepart(mm,@now) as char(2))
DECLARE @Day char(2) = cast(datepart(dd,@now) as char(2))
DECLARE @Hour char(2) = cast(datepart(hh,@now) as char(2))
DECLARE @Minute char(2) = cast(datepart(MINUTE, @now) as char(2))
DECLARE @OldLocation char(10)
DECLARE @NewLocation char(10)

DECLARE getByIDCursor CURSOR FOR 
    SELECT LineNumber, SUBSTRING(WORKING,1,2), SUBSTRING(WORKING, 4,1), location_site, location_ante, location_chan, call1_chan, call1_ante, chid,location_azim, call1_azim, azim
    FROM t_ESLoadRaw WHERE @p_Filename = OriginalFileName AND @p_username = Username 
    ORDER BY LineNumber ASC



OPEN getByIDCursor


-- Fetch the first row into the variable
FETCH NEXT FROM getByIDCursor INTO @LineNumber, @rowType, @cmdType, @location_site, @location_ante, @location_chan, @location_azim, @call1_chan, @call1_ante, @call1_azim, @chid, @azim

-- Loop through the cursor
WHILE @@FETCH_STATUS = 0
BEGIN

	IF @rowType = 'LK'
	BEGIN
		SELECT @NewLocation =
			SUBSTRING(
				Working,
				CHARINDEX(',', Working, CHARINDEX(',', Working) + 1) + 1,
				CHARINDEX(',', Working, CHARINDEX(',', Working, CHARINDEX(',', Working) + 1) + 1) - 
				CHARINDEX(',', Working, CHARINDEX(',', Working) + 1) - 1
			) 
		FROM t_ESLoadRaw where OriginalFileName = @p_Filename and LEFT(WORKING, 2) = 'LK' and RowDestination = 'location'

		SELECT @OldLocation = 
			SUBSTRING(
				Working,
				CHARINDEX(',', Working) + 1,
				CHARINDEX(',', Working, CHARINDEX(',', Working) + 1) - 
				CHARINDEX(',', Working) - 1
			) 
		FROM t_ESLoadRaw where OriginalFileName = @p_Filename and LEFT(WORKING, 2) = 'LK' and RowDestination = 'location'

		--Now with the old and new locations we need to update all 4 related tables.
		BEGIN TRAN

			UPDATE main.me_site
			SET Location = @NewLocation,
			Mdate = @mdate,
			MTime = @mtime
			Where Location = @OldLocation

			UPDATE main.me_ante
			SET Location = @NewLocation,
			Mdate = @mdate,
			MTime = @mtime
			Where Location = @OldLocation

			UPDATE main.me_azim
			SET Location = @NewLocation,
			Mdate = @mdate,
			MTime = @mtime
			Where Location = @OldLocation

			UPDATE main.me_chan
			SET Location = @NewLocation,
			Mdate = @mdate,
			MTime = @mtime
			Where Location = @OldLocation

		COMMIT TRAN

	END

	-- Fetch the next row
    FETCH NEXT FROM getByIDCursor INTO @LineNumber, @rowType, @cmdType, @location_site, @location_ante, @location_chan, @location_azim, @call1_chan, @call1_ante, @call1_azim, @chid, @azim
END

CLOSE getByIDCursor
DEALLOCATE getByIDCursor

END --Proc
GO

ALTER AUTHORIZATION ON [dbo].[usp_ESUpdateLK] TO SCHEMA OWNER;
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

-- ========== usp_ESValidate.sql ==========
IF OBJECT_ID(N'dbo.usp_ESValidate', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_ESValidate;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE PROCEDURE [dbo].[usp_ESValidate] (@p_Filename varchar(150), @p_username varchar(150) = 'FCSA',  @p_successYN char(1) OUTPUT)
AS

/*
This needs to check that mdate and mtime are not null or blank for all 4 tables.
**** We may have a bug here, we might generate errors for ALL rows if one row has an issue.
usp_ESValidate

****** Enhancements
1) We should check to see if every rowtype has the correct number of commas in it before we proceed.
	'CK','CT','CR', 'AK','AT','AR','AS', 'SK', 'SD', 'ZK', 'TE', 'TD', 'LK'
2) We need to group sites together so we can validate individual sites.  This will include all antennas and channels in that site.
	Maybe go from site SK to SK sequentially?
3)We have no way to issue warnings!! It's errors or nothing.


*/

BEGIN
DECLARE @RowDestination varchar(15)
SET @p_successYN = 'Y'  --Our default.
	 
--Update the ErrorYN and ErrorList fields
UPDATE t_ESLoadRaw
SET ErrorYN = 
	CASE 
		WHEN LEFT(WORKING, 2) NOT IN ('AK', 'AT', 'AR', 'AS','CK', 'CT', 'CR', 'SK', 'SD', 'ZK', 'TE', 'TD', 'LK') OR WORKING IS NULL THEN 'Y'
		ELSE 'N'
	END,
	ErrorList = 
	CASE 
		WHEN LEFT(WORKING, 2) NOT IN ('AK', 'AT', 'AR', 'AS','CK', 'CT', 'CR', 'SK', 'SD', 'ZK', 'TE', 'TD', 'LK') OR WORKING IS NULL THEN '| We have a row destintion that does not match one of Row Types|' + ISNULL(ErrorList,' ')
		ELSE ''
	END
WHERE OriginalFileName = @p_Filename AND Username = @p_username

--Check operation code.
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| Operation code is invalid - must be A(Add), D(Delete), N(No change), U(Update), LK(Location Change) or B(Blank-Out)|' + ISNULL(ErrorList,' ')
WHERE (LEFT(WORKING,2) IN ('AK', 'CK', 'SK', 'TT') AND SUBSTRING(WORKING,4,1) NOT IN ('A','D','N','U', 'B'))
OR (LEFT(WORKING,2) = 'ZK' AND SUBSTRING(WORKING,6,1) NOT IN ('A','D','N','U', 'B'))
AND OriginalFileName = @p_Filename AND Username = @p_username

--===========================================================================================================================
--select mdate_ante, mtime_ante, mdate_chan, mtime_chan, mdate_site, mtime_site, mdate_azim, mtime_azim from t_ESLoadRaw
--Make sure that mdate/mtime is not null or blank for all 4 tables.
--Populate variables based on the row.
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mdate_site can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('SK')
AND RowDestination = 'site'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mdate_site) < 1 or mdate_site is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mtime_site can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('SK')
AND RowDestination = 'site'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mtime_site) < 1 or mtime_site is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mdate_ante can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('AK')
AND RowDestination = 'ante'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mdate_ante) < 1 or mdate_ante is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mtime_ante can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('AK')
AND RowDestination = 'ante'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mtime_ante) < 1 or mtime_ante is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mdate_chan can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('CK')
AND RowDestination = 'chan'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mdate_chan) < 1 or mdate_chan is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mtime_chan can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('CK')
AND RowDestination = 'chan'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mtime_chan) < 1 or mtime_chan is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mdate_azim can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('ZK')
AND RowDestination = 'azim'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mdate_azim) < 1 or mdate_azim is NULL)

UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| mtime_azim can not be NULL or blank ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('ZK')
AND RowDestination = 'azim'  
AND OriginalFileName = @p_Filename 
AND Username = @p_username
AND (len(mtime_azim) < 1 or mtime_azim is NULL)


--Make sure cmd_ante is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| cmd_ante can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('AK')
AND cmd_ante IS NULL
AND RowDestination = 'ante'  
AND OriginalFileName = @p_Filename and Username = @p_username

--Make sure cmd_chan is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| cmd_chan can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('CK')
AND cmd_chan IS NULL
AND RowDestination = 'chan'  
AND OriginalFileName = @p_Filename and Username = @p_username

--Make sure cmd_site is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| cmd_site can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('SK')
AND cmd_site IS NULL
AND RowDestination = 'site'  
AND OriginalFileName = @p_Filename and Username = @p_username

--Make sure cmd_azim is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| cmd_azim can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('ZK')
AND cmd_azim IS NULL
AND RowDestination = 'azim'  
AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure location_site is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| location_site can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SK') 
	AND location_site IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure name_site is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| name_site can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SK') 
	AND name_site IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure site province is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| prov can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SK') 
	AND prov IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username
	
-- Make sure site operator is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| oper can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SK') 
	AND oper IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Latitude is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| latit can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND latit IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username	

-- Make sure Longitude is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| longit can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND longit IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Ground is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| grnd can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND grnd IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Radio is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| radio can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND radio IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Radio is A, B or C
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| radio must be A, B or C ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND radio NOT IN ('A', 'B', 'C') 
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Rain is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| rain can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND rain IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Rain is between 0 and 99
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| rain should be between 0 and 99 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND rain < 0 OR rain > 99
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure site Status is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| stats can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND stats IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure site Status is between 0 and 8
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| stats must be between 0 and 8 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SD') 
	AND stats < 0 OR stats > 8
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure Operator-Type is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| oprtyp can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('SK') 
	AND oprtyp IS NULL
	AND RowDestination = 'site'  
	AND OriginalFileName = @p_Filename and Username = @p_username
--------------------------------------------------------------------------------------------------------------------
-- Make sure location_ante is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| location_ante can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AK') 
	AND location_ante IS NULL
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure call1_ante is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| call1_ante can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AK') 
	AND call1_ante IS NULL
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username

--Make sure g_t (Gain Temp) ante is between -99.9 to 99.9
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| g_t must be between -99.9 to 99.9 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AR') 
	AND g_t < -99.9 OR g_t > 99.9
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username 

--Make sure lnat (Noise Temp) ante is between 0.0 to 999.9
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| lnat must be between 0 to 999.9 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AR') 
	AND lnat < 0.0 OR lnat > 999.9
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username 

--Make sure aht (Antenna Height) is between 0.0 to 1000.0
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| aht must be between 0.0 to 1000.0 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AT') 
	AND aht < 0.0 OR lnat > 1000.0
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username 

--Make sure satlongs is E or W
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| satlongs must be E or W ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AS') 
	AND satlongs NOT IN ('E', 'W')
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username 

--Make sure sarc1 (Arc Orbit Center) is between -180.0 to 180.0
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| sarc1 must be between -180.0 to 180.0 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AS') 
	AND sarc1 < -180.0 OR sarc1 > 180.0
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username 

--Make sure sarc2 (Arc Half Width) is between 0.0 to 90.0
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| sarc1 must be between 0.0 to 90.0 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AS') 
	AND sarc2 < 0.0 OR sarc2 > 90.0
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username	

--Make sure stata is between 0 to 8
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| stata must be between 0 to 8 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AK') 
	AND stata < 0 OR stata > 8
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username	

--Make sure antref (Antenna Reference) is between 0 to 999999
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| antref must be between 0 to 999999 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AK') 
	AND antref < 0 OR antref > 999999
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username
---------------------------------------------------------------------------------------------------------------------
-- Make sure call1_azim is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| call1_azim can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AZ') 
	AND call1_azim IS NULL
	AND RowDestination = 'azim'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure location_azim is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| location_azim can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AZ') 
	AND location_azim IS NULL
	AND RowDestination = 'azim'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure azim is not null
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| azim can not be NULL ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AZ') 
	AND azim IS NULL
	AND RowDestination = 'azim'  
	AND OriginalFileName = @p_Filename and Username = @p_username

--Make sure elev (Elevation) is between -90.0 to 90.0
UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| antref must be between 0 to 999999 ' + isNULL(ErrorList,' ')
	WHERE LEFT(WORKING,2) IN ('AK') 
	AND antref < 0 OR antref > 999999
	AND RowDestination = 'ante'  
	AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure location_chan is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| location_chan can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('CK') 
AND location_chan IS NULL
AND RowDestination = 'chan'  
AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure call1_chan is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| call1_chan can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('CK') 
AND call1_chan IS NULL
AND RowDestination = 'chan'  
AND OriginalFileName = @p_Filename and Username = @p_username

-- Make sure chid is not null
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y', ErrorList = '| chid can not be NULL ' + isNULL(ErrorList,' ')
WHERE LEFT(WORKING,2) IN ('CK') 
AND chid IS NULL
AND RowDestination = 'chan'  
AND OriginalFileName = @p_Filename and Username = @p_username

-------------------------------------------------------------------------------------------------------------------------------------------
--Make sure site location is not already exist if we are adding a new one
IF EXISTS (Select location from main.me_site where location in (select location_site from t_ESLoadRaw where OriginalFileName = @p_Filename and @p_Username = Username AND cmd_site = 'A') )
BEGIN
	UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', ErrorList = '| Record with this location already exists in the database. |' + isNULL(ErrorList,' ')
	WHERE RowDestination = 'site' AND LEFT(WORKING,2) IN ('SK') AND cmd_site = 'A' AND SUBSTRING(WORKING, 4, 1) = 'A'
	AND OriginalFileName = @p_Filename and Username = @p_username
END
--------------------------------------------------------------------------------------------------------------------------------------------
--Make sure that there is not already an existing ante if we are adding a new one (cheking based on PKs).
IF EXISTS (SELECT 1 FROM main.me_ante AS ma
	WHERE EXISTS(SELECT 1 FROM t_ESLoadRaw AS r
        WHERE ma.location = r.location_ante AND ma.call1 = r.call1_ante AND r.OriginalFileName = @p_Filename AND r.Username = @p_Username AND r.cmd_ante = 'A'))
BEGIN
	UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', 
		ErrorList = '| Record with this location and call1 already exists in the database. |' + ISNULL(ErrorList,' ')
	WHERE RowDestination = 'ante' AND LEFT(WORKING,2) IN ('AK') AND cmd_ante = 'A' AND SUBSTRING(WORKING, 4, 1) = 'A' AND OriginalFileName = @p_Filename AND Username = @p_username
END
-------------------------------------------------------------------------------------------------------------------------------------------
--Make sure that there is not already an existing channel if we are adding a new one (cheking based on PKs).
IF EXISTS (SELECT 1 FROM main.me_chan AS mc
	WHERE EXISTS(SELECT 1 FROM t_ESLoadRaw AS r
        WHERE mc.location = r.location_chan AND mc.call1 = r.call1_chan AND mc.chid = r.chid 
		AND r.OriginalFileName = @p_Filename AND r.Username = @p_username AND r.cmd_azim = 'A'))
BEGIN
	UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', 
		ErrorList = '| Record with this location, call1 and chid already exists in the database. |' + ISNULL(ErrorList,' ')
	WHERE RowDestination = 'chan' AND LEFT(WORKING,2) IN ('CK') AND cmd_chan = 'A' AND SUBSTRING(WORKING, 4, 1) = 'A' AND OriginalFileName = @p_Filename AND Username = @p_username
END
------------------------------------------------------------------------------------------------------------------------------------------
--Make sure that there is not already an existing azimuth if we are adding a new one (cheking based on PKs).
IF EXISTS (SELECT 1 FROM main.me_azim AS mz
	WHERE EXISTS(SELECT 1 FROM t_ESLoadRaw AS r
        WHERE mz.location = r.location_azim AND mz.call1 = r.call1_azim AND mz.azim = r.azim AND r.OriginalFileName = @p_Filename AND r.Username = @p_username AND r.cmd_azim = 'A'))
BEGIN
	UPDATE t_ESLoadRaw
	SET ErrorYN = 'Y', 
		ErrorList = '| Record with this location, call1 and azim already exists in the database. |' + ISNULL(ErrorList,' ')
	WHERE RowDestination = 'azim' AND LEFT(WORKING,2) IN ('ZK') AND cmd_azim = 'A' AND SUBSTRING(WORKING, 6, 1) = 'A' AND OriginalFileName = @p_Filename AND Username = @p_username
END
--------------------------------------------------------------------------------------------------------------------------------------------
--Get error if the data is already exist in the main.me_ante table
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'PK Violation Error in usp_ESValidate for file ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
	WHERE EXISTS(
	SELECT 1 
	FROm main.me_ante m
	WHERE SUBSTRING(t_ESLoadRaw.WORKING,4,1) = 'A'		
	AND t_ESLoadRaw.call1_ante = m.call1  
	AND t_ESLoadRaw.location_ante = m.location 
	AND OriginalFileName = @p_Filename AND Username = @p_username)

	
--Get error if the data is already exist in the main.me_chan table
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'PK Violation Error in usp_ESValidate for file ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
	WHERE EXISTS(
	SELECT 1 
	FROm main.me_chan m
	WHERE SUBSTRING(t_ESLoadRaw.WORKING,4,1) = 'A'		
	AND t_ESLoadRaw.call1_chan = m.call1  
	AND t_ESLoadRaw.location_chan = m.location 
	AND t_ESLoadRaw.chid = m.chid 
	AND OriginalFileName = @p_Filename AND Username = @p_username)


--Get error if the data is already exist in the main.me_site table
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'PK Violation Error in usp_ESValidate for file ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
	WHERE EXISTS(
	SELECT 1 
	FROm main.me_site m
	WHERE SUBSTRING(t_ESLoadRaw.WORKING,4,1) = 'A'		  
	AND t_ESLoadRaw.location_site = m.location 
	AND OriginalFileName = @p_Filename AND Username = @p_username)


--Get error if the data is already exist in the main.me_azim table
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'PK Violation Error in usp_ESValidate for file ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
	WHERE EXISTS(
	SELECT 1 
	FROm main.me_azim m
	WHERE SUBSTRING(t_ESLoadRaw.WORKING,4,1) = 'A'		
	AND t_ESLoadRaw.call1_azim = m.call1  
	AND t_ESLoadRaw.location_azim = m.location 
	AND t_ESLoadRaw.azim = m.azim 
	AND OriginalFileName = @p_Filename AND Username = @p_username)
-------------------------------------------------------------------------------------------------------------------------
-------------------------------------------------------------------------------------------------------------------------
------VALIDATION TO ADD NEW ANTENNA, CHANNEL AND AZIMUTH
--Before adding an antenna make sure the site exists for the antenna
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Antenna addition failed because site not found. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
FROM t_ESLoadRaw
WHERE SUBSTRING(WORKING, 4, 1) = 'A' AND SUBSTRING(WORKING, 1, 2) = 'AK'  AND OriginalFileName = @p_Filename AND Username = @p_username    --Means we are adding an antenna
AND NOT EXISTS (
    SELECT 1
    FROM main.me_site
    WHERE location = t_ESLoadRaw.location_ante)
AND NOT EXISTS(   --Checking for existance in the raw table
	SELECT location_site FROM t_ESLoadRaw
	WHERE SUBSTRING(WORKING, 4, 1) = 'A' AND SUBSTRING(WORKING, 1, 2) = 'SK' AND OriginalFileName = @p_Filename AND Username = @p_username ) 


--Before adding a channel make sure the antenna exists for the channel
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Channel addition failed because antenna not found. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
FROM t_ESLoadRaw
WHERE SUBSTRING(WORKING, 4, 1) = 'A' AND SUBSTRING(WORKING, 1, 2) = 'CK' AND OriginalFileName = @p_Filename AND Username = @p_username 
AND NOT EXISTS (
    SELECT 1
    FROM main.me_ante
	WHERE location = t_ESLoadRaw.location_chan AND call1 = t_ESLoadRaw.call1_chan)
AND NOT EXISTS(   --Checking for existance in the raw table
	SELECT location_ante, call1_ante FROM t_ESLoadRaw
	WHERE SUBSTRING(WORKING, 4, 1) = 'A' AND SUBSTRING(WORKING, 1, 2) = 'AK' AND OriginalFileName = @p_Filename AND Username = @p_username ) 

   
--Before adding an azimuth make sure the antenna exists for the azimuth
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Azimuth addition failed because antenna not found. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
FROM t_ESLoadRaw
WHERE SUBSTRING(WORKING, 6, 1) = 'A' AND SUBSTRING(WORKING, 1, 2) = 'ZK' AND OriginalFileName = @p_Filename AND Username = @p_username 
AND NOT EXISTS (
    SELECT 1
    FROM main.me_ante
    WHERE location = t_ESLoadRaw.location_azim AND call1 = t_ESLoadRaw.call1_azim)
AND NOT EXISTS(
	SELECT location_ante, call1_ante FROM t_ESLoadRaw
	WHERE SUBSTRING(WORKING, 4, 1) = 'A' AND SUBSTRING(WORKING, 1, 2) = 'AK' AND OriginalFileName = @p_Filename AND Username = @p_username )

------VALIDATION TO DELETE A SITE, ANTENNA, CHANNEL AND AZIMUTH
--Before deleting a site make sure the antenna does not exist
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Site deletion failed because the antenna still exists. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
WHERE OriginalFileName = @p_Filename AND Username = @p_username
AND SUBSTRING(WORKING, 1, 2) = 'SK' AND SUBSTRING(WORKING, 4, 1) = 'D'
AND location_ante NOT IN (
	SELECT DISTINCT s.location_site FROM  t_ESLoadRaw s, t_ESLoadRaw a
	WHERE s.location_site = a.location_ante) 
AND EXISTS (
    SELECT 1
    FROM main.me_ante
    WHERE location = t_ESLoadRaw.location_site)

--Before deleting an antenna make sure the channel does not exist
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Antenna deletion failed because the channel still exists. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
WHERE OriginalFileName = @p_Filename AND Username = @p_username
AND SUBSTRING(WORKING, 1, 2) = 'AK' AND SUBSTRING(WORKING, 4, 1) = 'D'
AND location_chan NOT IN (
	SELECT DISTINCT a.location_ante FROM  t_ESLoadRaw a, t_ESLoadRaw c
	WHERE a.location_ante = c.location_chan)
AND call1_chan NOT IN (
	SELECT DISTINCT a.call1_ante FROM  t_ESLoadRaw a, t_ESLoadRaw c
	WHERE a.call1_ante = c.call1_chan)   
AND EXISTS (
    SELECT 1
    FROM main.me_chan
    WHERE location = t_ESLoadRaw.location_ante AND call1 = t_ESLoadRaw.call1_ante)

--Before deleting an antenna make sure the azimuth does not exist
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Antenna deletion failed because the azimuth still exists. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' + ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
WHERE OriginalFileName = @p_Filename AND Username = @p_username
AND SUBSTRING(WORKING, 1, 2) = 'AK' AND SUBSTRING(WORKING, 4, 1) = 'D'
AND location_azim NOT IN (
	SELECT DISTINCT a.location_ante FROM  t_ESLoadRaw a, t_ESLoadRaw z
	WHERE a.location_ante = z.location_azim) 
AND call1_azim NOT IN (
	SELECT DISTINCT a.call1_ante FROM  t_ESLoadRaw a, t_ESLoadRaw z
	WHERE a.call1_ante = z.call1_azim)   
AND EXISTS (
    SELECT 1
    FROM main.me_azim
    WHERE location = t_ESLoadRaw.location_ante AND call1 = t_ESLoadRaw.call1_ante)

-------CHECK ORPHANS
--Check if there is an antenna but the corresponding site does not exist
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Corresponding site for the antenna with call1 = ' + LTRIM(RTRIM(call1_ante)) + ' and location = ' 
	+ LTRIM(RTRIM(location_ante)) + ' does not exist. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' 
	+ ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
WHERE OriginalFileName = @p_Filename AND Username = @p_username
AND location_ante NOT IN (
	SELECT DISTINCT s.location_site FROM  t_ESLoadRaw s, t_ESLoadRaw a
	WHERE s.location_site = a.location_ante 
	AND (s.cmd_site = 'A' OR s.cmd_site = 'U') --If the site is in the file already, we are OK. 
	AND SUBSTRING(a.WORKING, 1, 2) = 'AK' 
	AND a.OriginalFileName = @p_Filename AND a.Username = @p_username
	AND s.OriginalFileName = @p_Filename AND s.Username = @p_username
	)AND call1_ante IS NOT NULL
--OR location_ante NOT IN (SELECT location FROM main.me_site)
AND location_ante NOT IN (SELECT location FROM main.me_site)



--Check if there is a channel but the corresponding antenna does not exist
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Corresponding antenna for the channel with call1 = ' + LTRIM(RTRIM(call1_chan)) + ' and location = ' 
	+ LTRIM(RTRIM(location_chan)) + ' does not exist. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' 
	+ ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
WHERE OriginalFileName = @p_Filename AND Username = @p_username
AND location_chan NOT IN (
	SELECT DISTINCT a.location_ante FROM  t_ESLoadRaw a, t_ESLoadRaw c
	WHERE a.location_ante = c.location_chan AND a.call1_ante = c.call1_chan
	AND SUBSTRING(c.WORKING, 1, 2) = 'CK' 
	AND c.OriginalFileName = @p_Filename AND c.Username = @p_username
	AND a.OriginalFileName = @p_Filename AND a.Username = @p_username
)AND call1_chan IS NOT NULL
AND location_chan NOT IN (SELECT location FROM main.me_ante)

--Check if there is an azimuth but the corresponding antenna does not exist
UPDATE t_ESLoadRaw
SET ErrorYN = 'Y',
	ErrorList = 'Corresponding antenna for the azimuth with call1 = ' + LTRIM(RTRIM(call1_azim)) + ' and location = ' 
	+ LTRIM(RTRIM(location_azim)) + ' does not exist. ' + ISNULL(@p_Filename, 'Null filename') + ' for line number ' 
	+ ISNULL(CAST(LineNumber AS varchar(32)), 'Null LineNumber')
WHERE OriginalFileName = @p_Filename AND Username = @p_username
AND location_azim NOT IN (
	SELECT DISTINCT a.location_ante FROM  t_ESLoadRaw a, t_ESLoadRaw z
	WHERE a.location_ante = z.location_azim AND a.call1_ante = z.call1_azim
	AND SUBSTRING(z.WORKING, 1, 2) = 'ZK' 
	AND z.OriginalFileName = @p_Filename AND z.Username = @p_username
	AND a.OriginalFileName = @p_Filename AND a.Username = @p_username
)AND call1_azim IS NOT NULL
AND location_azim NOT IN (SELECT location FROM main.me_ante)
-------------------------------------------------------------------------------------------------------------------------
-------------------------------------------------------------------------------------------------------------------------
IF @@ERROR != 0
BEGIN
	UPDATE t_ProcessingFilesListES 
	SET ErrorYN = 'Y', ValidatedYN = 'N'
	Where ActiveWorkingFileYN = 'Y'

	UPDATE t_ESLoadRaw 
	SET ErrorList = ErrorList +  '| Validation Error ' + cast(@@ERROR as Varchar(500))
	Where OriginalFileName = @p_FileName AND Username = @p_username

	SET @p_successYN = 'N'  --We had an error
END --IF
/*
	ELSE
BEGIN
	UPDATE t_ProcessingFilesListES
	SET ValidatedYN = 'Y'
	Where ActiveWorkingFileYN = 'Y'
END --Else 
*/

--Check for error entries in t_ESLoadRaw
IF EXISTS(SELECT 1 FROM t_ESLoadRaw WHERE  OriginalFileName = @p_Filename AND Username = @p_username AND ErrorYN = 'Y')
BEGIN
	SET @p_successYN = 'N'
	UPDATE t_ProcessingFilesListES
	SET ValidatedYN = 'N', ErrorYN = 'Y'
	WHERE ActiveWorkingFileYN = 'Y'
END--Error check
ELSE -- We are checking if there is an error 
BEGIN
	UPDATE t_ProcessingFilesListES 
			SET ErrorYN = 'N', ValidatedYN = 'Y'
			Where ActiveWorkingFileYN = 'Y'
END --Else

END --PROC
GO

ALTER AUTHORIZATION ON [dbo].[usp_ESValidate] TO SCHEMA OWNER;
GO

-- ========== usp_ESUpdate.sql ==========
IF OBJECT_ID(N'dbo.usp_ESUpdate', N'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_ESUpdate;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE PROCEDURE [dbo].[usp_ESUpdate] (@p_Filename varchar(150), @p_username varchar(150) = 'FCSA')
AS
/*
This proc is updating the main table based on the row type (AK, SK, CK, GK, TT) and command type (A, U, D, N)
We find the data delete old data from main table before inserting new data!
----We are going to try removing redundant deletion statements...
*/
BEGIN	
-----Parameters
--DECLARE @p_Filename varchar(150)
--DECLARE @p_username varchar(150) = 'FCSA'
DECLARE @OriginalFileName varchar(125) = @p_Filename 
DECLARE @Username varchar(125) = @p_username
DECLARE @call1_chan char(9)
DECLARE @location_chan char(10)
DECLARE @chid char(4)
DECLARE @location_ante char(10)
DECLARE @call1_ante char(9)
DECLARE @location_site char(10)
DECLARE @location_azim char(10)
DECLARE @call1_azim char(9)
DECLARE @azim real
DECLARE @rowType Char(2)
DECLARE @cmdType char(1)
DECLARE @source char(4)
DECLARE @ErrorMessage VARCHAR(4000) 
DECLARE @ErrorSeverity INT = 16
DECLARE @ErrorState INT = 1
DECLARE @LineNumber INT
DECLARE @SK_location CHAR(10)
DECLARE @AK_location CHAR(10)
DECLARE @AK_call1 CHAR(9)
DECLARE @CK_location CHAR(10)
DECLARE @CK_call1 CHAR(9)
DECLARE @CK_chid CHAR(4)
DECLARE @ZK_location CHAR(10)
DECLARE @ZK_call1 CHAR(9)
DECLARE @ZK_azim REAL
DECLARE @ZK_cmd CHAR(1)
DECLARE @SK_cmd CHAR(1)
DECLARE @CK_cmd CHAR(1)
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
    SELECT LineNumber, SUBSTRING(WORKING,1,2), SUBSTRING(WORKING, 4,1), location_site, location_ante, location_chan, call1_chan, call1_ante, chid,location_azim, call1_azim, azim
    FROM t_ESLoadRaw WHERE @p_Filename = OriginalFileName AND @p_username = Username 
    ORDER BY LineNumber ASC

/*
DECLARE getByIDCursor2 CURSOR FOR 
	SELECT LineNumber, SUBSTRING(WORKING,1,2), SUBSTRING(WORKING, 6,1), location_azim, call1_azim, azim
    FROM t_ESLoadRaw WHERE @p_Filename = OriginalFileName AND @p_username = Username 
    ORDER BY LineNumber ASC
*/

BEGIN TRAN
OPEN getByIDCursor
--OPEN getByIDCursor2

-- Fetch the first row into the variable
FETCH NEXT FROM getByIDCursor INTO @LineNumber, @rowType, @cmdType, @location_site, @location_ante, @location_chan, @location_azim, @call1_chan, @call1_ante, @call1_azim, @chid, @azim

-- Loop through the cursor
WHILE @@FETCH_STATUS = 0
BEGIN
    -------processing logic for each row
	------substring(WORKING,4,1) not in ('A','D','N','U') and cmd type and Row type
	------------?????????????????????????????? Do we have cmd 'P' here?????????????????????????????????????????????????????????????????????????
	IF @rowType = 'TE'  --Here we process the title record.
		BEGIN
			IF @cmdType  = 'U'
			BEGIN
				SELECT @source = source
				FROM t_ESLoadRaw 
				WHERE @LineNumber = LineNumber
			END --U

		/*
			--P means that the file is proccessed already we will have error here
			IF @cmdType  = 'P'
			BEGIN
				--SELECT * FROM t_ESLoadRaw WHERE @LineNumber = LineNumber
				SET @ErrorMessage = 'The ' + @OriginalFileName +  ' file has been updated already'
			END--P
		*/

			--We have an error here for unknown cmd type
			IF @cmdType != 'U' --AND @cmdType != 'P'
			BEGIN			
				SET @ErrorMessage = 'Invalid cmdType for TE rows in usp_ESUpdate for file '  + @OriginalFileName + ' for row number ' + @LineNumber + ' and cmdType is ' + @cmdType
				RAISERROR (@ErrorMessage, -- Message text.
							@ErrorSeverity, -- Severity.
							@ErrorState -- State.
							)
				END--Not U
	END --TE

	----SK--------------------------------------------------------------------------------------------------------------------------------------------------------
	----grab the PK based on the data in WORKING Row (location)
	IF @rowType = 'SK' --Here we process ALL(2) site rows at once.
	BEGIN
		----Here we populate @SK_location because we use it in SD row
		SELECT @SK_cmd = cmd_site,
			   @SK_location = location_site 
		FROM t_ESLoadRaw 
		WHERE LineNumber = @LineNumber

		IF @SK_cmd = 'D' 
		BEGIN
			--To delete data in updating procedure, we need to delete from the main.me_site table
			--Here is the delete statement
			DELETE FROM main.me_site 
			WHERE location = @SK_location
		END --D

		IF @SK_cmd  = 'A' 
		BEGIN
			--For adding new data in updating procedure we need to INSERT into the main table from the raw table
			--Here is the INSERT statement
			INSERT INTO  main.me_site 
			([location],[name],[prov],[oper],[oprtyp],[mdate],[mtime])
			SELECT [location_site],[name_site],[prov],[oper],[oprtyp],[mdate_site],[mtime_site] 
			FROM t_ESLoadRaw WHERE LineNumber = @LineNumber

			UPDATE main.me_site 
			SET latit = r.latit, strlatit = r.strlatit, strlatits = r.strlatits, longit = r.longit, strlongit = r.strlongit, strlongits = r.strlongits,
				grnd = r.grnd, radio = r.radio, rain = r.rain, sdate = r.sdate, stats = r.stats, nots = r.nots, reg = r.reg
			FROM t_ESLoadRaw r 
			WHERE  main.me_site.location = @SK_location and LineNumber = @LineNumber + 1 
		END --A

		IF @SK_cmd  = 'U'
		BEGIN
			--For an update we need to DELETE from the main table first
			--Then INSERT into the main table from the raw table 
			--There is a bug here, the main table does not get the name it should.
			--Here is the DELETE statement
			DELETE FROM main.me_site WHERE location = @SK_location

			--Here is the INSERT statement
			INSERT INTO  main.me_site 
			([location],[name],[prov],[oper],[oprtyp],[mdate],[mtime])
			SELECT [location_site],[name_site],[prov],[oper],[oprtyp],[mdate_site],[mtime_site] 
			FROM t_ESLoadRaw WHERE LineNumber = @LineNumber

			UPDATE main.me_site 
			SET latit = r.latit, strlatit = r.strlatit, strlatits = r.strlatits, longit = r.longit, strlongit = r.strlongit, strlongits = r.strlongits,
				grnd = r.grnd, radio = r.radio, rain = r.rain, sdate = r.sdate, stats = r.stats, nots = r.nots, reg = r.reg
			FROM t_ESLoadRaw r 
			WHERE  main.me_site.location = @SK_location and LineNumber = @LineNumber + 1
		END --U

		----IF @rowType = 'SK' AND @cmdType  = 'N' we do nothing (NO CHANGE)
		IF @SK_cmd != 'A' AND @SK_cmd != 'D' AND @SK_cmd != 'U' AND @SK_cmd != 'N' AND @SK_cmd != 'B'
		BEGIN			
			SET @ErrorMessage = 'Invalid cmdType for SK rows in usp_ESUpdate for file '  + @OriginalFileName + ' for row number ' + @LineNumber + ' and cmdType is ' + @SK_cmd
			RAISERROR (@ErrorMessage, -- Message text.
						@ErrorSeverity, -- Severity.
						@ErrorState -- State.
						)
		END--Invalid cmdType
	END --SK

	----AK-----------------------------------------------------------------------------------------------------------------------------------------------------------
	--grab the PK based on the data in WORKING row (location, call1)
	IF @rowType = 'AK' --Here we process ALL(4) antenna rows in the raw table for that PK.
	BEGIN
		----Here we populate @AK_ variables because we use it in AT(Next Row) and AR(Next+1 Row) and AS(next+2 row) row
		SELECT @AK_cmd = cmd_ante,
			   @AK_location = location_ante, 
			   @AK_call1 = call1_ante 
		FROM t_ESLoadRaw 
		WHERE LineNumber = @LineNumber

		IF @AK_cmd = 'D'  
		BEGIN
			--To delete data in updating procedure, we need to delete from the main.me_ante table
			--Here is the DELETE statement
			DELETE FROM main.me_ante 
			WHERE location = @AK_location 
			AND call1 = @AK_call1 
		END --D

			IF @AK_cmd = 'A'
			BEGIN
				--For adding new data in updating procedure we need to INSERT into the main table from the raw table				
				--Here is the INSERT statement
				INSERT INTO  main.me_ante 
				([location],[call1],[licence],[stata],[nota],[antref],[mdate],[mtime])				
			    SELECT [location_ante],[call1_ante],[licence],[stata],[nota], [antref],[mdate_ante],[mtime_ante] 
			    FROM t_ESLoadRaw r 
				WHERE r.LineNumber = @LineNumber

				UPDATE main.me_ante
				SET  txband = r.txband, acodetx = r.acodetx, afslt = r.afslt, txhgmax = r.txhgmax, txpre = r.txpre, txtro = r.txtro, aht = r.aht, az = r.az, el = r.el
				FROM t_ESLoadRaw r 
				WHERE @AK_location = main.me_ante.location 
				AND @AK_call1 = call1 
				AND r.LineNumber = @LineNumber + 1						


				UPDATE main.me_ante 
				SET rxband = r.rxband, acoderx = r.acoderx, afslr = r.afslr, rxhgmax = r.rxhgmax, rxpre = r.rxpre, rxtro = r.rxtro, g_t = r.g_t, lnat = r.lnat
				FROM t_ESLoadRaw r 
				WHERE @AK_location = main.me_ante.location
				AND @AK_call1 = call1 
				AND r.LineNumber = @LineNumber + 2


				UPDATE main.me_ante 
				SET satname = r.satname, op2 = r.op2, orbit = r.orbit, satlong = r.satlong, satlongs = r.satlongs, satlongit = r.satlongit, sarc1 = r.sarc1, sarc2 = r.sarc2
				FROM t_ESLoadRaw r 
				WHERE @AK_location = main.me_ante.location
				AND @AK_call1 = call1 
				AND r.LineNumber = @LineNumber + 3
			END --A


			IF @AK_cmd  = 'U'
			BEGIN
				--For an update we need to DELETE from the main table first
				--Then INSERT into the main table from the raw table 
				--Here is the DELETE statement
				DELETE FROM main.me_ante 
				WHERE location = @AK_location 
				AND call1 = @AK_call1 				
				
				--Here is the INSERT statement
				INSERT INTO  main.me_ante 
				([location],[call1],[licence],[stata],[nota],[antref],[mdate],[mtime])				
			    SELECT [location_ante],[call1_ante],[licence],[stata],[nota], [antref],[mdate_ante],[mtime_ante] 
			    FROM t_ESLoadRaw r 
				WHERE r.LineNumber = @LineNumber

				UPDATE main.me_ante
				SET  txband = r.txband, acodetx = r.acodetx, afslt = r.afslt, txhgmax = r.txhgmax, txpre = r.txpre, txtro = r.txtro, aht = r.aht, az = r.az, el = r.el
				FROM t_ESLoadRaw r 
				WHERE @AK_location = main.me_ante.location 
				AND @AK_call1 = call1 
				AND r.LineNumber = @LineNumber + 1						


				UPDATE main.me_ante 
				SET rxband = r.rxband, acoderx = r.acoderx, afslr = r.afslr, rxhgmax = r.rxhgmax, rxpre = r.rxpre, rxtro = r.rxtro, g_t = r.g_t, lnat = r.lnat
				FROM t_ESLoadRaw r 
				WHERE @AK_location = main.me_ante.location
				AND @AK_call1 = call1 
				AND r.LineNumber = @LineNumber + 2


				UPDATE main.me_ante 
				SET satname = r.satname, op2 = r.op2, orbit = r.orbit, satlong = r.satlong, satlongs = r.satlongs, satlongit = r.satlongit, sarc1 = r.sarc1, sarc2 = r.sarc2
				FROM t_ESLoadRaw r 
				WHERE @AK_location = main.me_ante.location
				AND @AK_call1 = call1 
				AND r.LineNumber = @LineNumber + 3
			END --U

			----IF @rowType = 'AK' AND @cmdType  = 'N' we do nothing (NO CHANGE)

			IF @AK_cmd != 'A' AND @AK_cmd != 'D' AND @AK_cmd != 'U' AND @AK_cmd != 'N' AND @AK_cmd != 'B'
			BEGIN			
				SET @ErrorMessage = 'Invalid cmdType for AK rows in usp_ESUpdate for file '  + @OriginalFileName + ' for row number ' + @LineNumber + ' and cmdType is ' + @AK_cmd
				RAISERROR (@ErrorMessage, -- Message text.
						   @ErrorSeverity, -- Severity.
						   @ErrorState -- State.
				)
			END--Invalid cmdType
	END --AK

	----CK-----------------------------------------------------------------------------------------------------------------------------------------------------------
	----grab the PK based on the data in WORKING Row (location, call1, chid)
	IF @rowType = 'CK' --Here we process ALL(3) chan rows in the raw table for that PK.
	BEGIN
		----Here we populate @CK_ variables because we use it in CT(Next Row) and CR(Next+1 Row) 
		SELECT @CK_cmd = cmd_chan,
			   @CK_location = location_chan, 
			   @CK_call1 = call1_chan,  
			   @CK_chid = chid
		FROM t_ESLoadRaw 
		WHERE LineNumber = @LineNumber

		IF @CK_cmd = 'D'
		BEGIN
			--To delete data in updating procedure, we need to delete from the main.me_chan table
			--Here is the delete statement			
			DELETE FROM main.me_chan 
			WHERE location = @CK_location 
			AND call1 = @CK_call1 			
			AND chid = @CK_chid
		END --D

		IF @CK_cmd  = 'A'
			BEGIN
			--For adding new data in updating procedure we need to INSERT into the main table from the raw table
			--Here is the INSERT statement
			INSERT INTO  main.me_chan 		
			([location],[call1],[chid],[notc],[mdate],[mtime])			
			SELECT [location_chan],[call1_chan],[chid],[notc],[mdate_chan],[mtime_chan]
			FROM t_ESLoadRaw 
			WHERE LineNumber = @LineNumber

			UPDATE main.me_chan
			SET freqtx = r.freqtx, poltx = r.poltx, maxtxpower = r.maxtxpower, pwrtx = r.pwrtx, p4khz = r.p4khz, eqpttx = r.eqpttx, 
			traftx = r. traftx, stattx = r.stattx, srvctx = r.srvctx, feetx = r.feetx
			FROM t_ESLoadRaw r 
			WHERE  @CK_location = main.me_chan.location 
			AND @CK_call1 = call1 
			AND @CK_chid = main.me_chan.chid 
			AND LineNumber = @LineNumber + 1
			
			UPDATE main.me_chan
			SET freqrx = r.freqrx, polrx = r.polrx, pwrrx = r.pwrrx, eqptrx = r.eqptrx, trafrx = r.trafrx, i20 = r.i20, 
			it01 = r. it01, ip01 = r.ip01, statrx = r.statrx, srvcrx = r.srvcrx, feerx = r.feerx
			FROM t_ESLoadRaw r 
			WHERE  @CK_location = main.me_chan.location 
			AND @CK_call1 = call1 
			AND @CK_chid = main.me_chan.chid 
			AND LineNumber = @LineNumber + 2
		END --A

		IF @CK_cmd  = 'U'
		BEGIN
			--For an update we need to DELETE from the main table first
			--Then INSERT into the main table from the raw table 
			--Here is the DELETE statement
			DELETE FROM main.me_chan
			WHERE location = @CK_location 
			AND call1 = @CK_call1 
			AND chid = @CK_chid

			--Here is the INSERT statement
			INSERT INTO  main.me_chan 		
			([location],[call1],[chid],[notc],[mdate],[mtime])			
			SELECT [location_chan],[call1_chan],[chid],[notc],[mdate_chan],[mtime_chan]
			FROM t_ESLoadRaw 
			WHERE LineNumber = @LineNumber

			UPDATE main.me_chan
			SET freqtx = r.freqtx, poltx = r.poltx, maxtxpower = r.maxtxpower, pwrtx = r.pwrtx, p4khz = r.p4khz, eqpttx = r.eqpttx, 
			traftx = r. traftx, stattx = r.stattx, srvctx = r.srvctx, feetx = r.feetx
			FROM t_ESLoadRaw r 
			WHERE  @CK_location = main.me_chan.location 
			AND @CK_call1 = call1 
			AND @CK_chid = main.me_chan.chid 
			AND LineNumber = @LineNumber + 1
			
			UPDATE main.me_chan
			SET freqrx = r.freqrx, polrx = r.polrx, pwrrx = r.pwrrx, eqptrx = r.eqptrx, trafrx = r.trafrx, i20 = r.i20, 
			it01 = r. it01, ip01 = r.ip01, statrx = r.statrx, srvcrx = r.srvcrx, feerx = r.feerx
			FROM t_ESLoadRaw r 
			WHERE  @CK_location = main.me_chan.location 
			AND @CK_call1 = call1 
			AND @CK_chid = main.me_chan.chid 
			AND LineNumber = @LineNumber + 2
		END --U

		----IF @rowType = 'CK' AND @cmdType  = 'N' we do nothing (NO CHANGE)

		IF @CK_cmd != 'A' AND @CK_cmd != 'D' AND @CK_cmd != 'U' AND @CK_cmd != 'N' AND @CK_cmd != 'B'
		BEGIN			
			SET @ErrorMessage = 'Invalid cmdType for CK rows in usp_ESUpdate for file '  + @OriginalFileName + ' for row number ' + @LineNumber + ' and cmdType is ' + @CK_cmd
			RAISERROR (@ErrorMessage, -- Message text.
						@ErrorSeverity, -- Severity.
						@ErrorState -- State.
			)
		END--Invalid cmdType
END --CK

----ZK-----------------------------------------------------------------------------------------------------------------------------------------------------------
	----grab the PK based on the data in WORKING Row (location, call1, azim)
	IF @rowType = 'ZK' --Here we process ALL(1) azim row in the raw table for that PK.
	BEGIN
		----Here we populate @ZK_ variables
		SELECT @ZK_cmd = cmd_azim,
			   @ZK_location = location_azim, 
			   @ZK_call1 = call1_azim,  
			   @ZK_azim = azim
		FROM t_ESLoadRaw 
		WHERE LineNumber = @LineNumber

		IF @ZK_cmd = 'D'
		BEGIN
			--To delete data in updating procedure, we need to delete from the main.me_azim table
			--Here is the delete statement			
			DELETE FROM main.me_azim 
			WHERE location = @ZK_location 
			AND call1 = @ZK_call1 			
			AND azim = @ZK_azim
		END --D

		IF @ZK_cmd  = 'A'
			BEGIN
			--For adding new data in updating procedure we need to INSERT into the main table from the raw table
			--Here is the INSERT statement
			INSERT INTO  main.me_azim 		
			([location],[call1],[azim],[elev],[dist],[loss],[mdate],[mtime])			
			SELECT [location_azim],[call1_azim],[azim],[elev],[dist],[loss],[mdate_azim],[mtime_azim]
			FROM t_ESLoadRaw 
			WHERE LineNumber = @LineNumber
		END --A

		IF @ZK_cmd  = 'U'
		BEGIN
			--For an update we need to DELETE from the main table first
			--Then INSERT into the main table from the raw table 
			--Here is the DELETE statement
			DELETE FROM main.me_azim
			WHERE location = @ZK_location 
			AND call1 = @ZK_call1 			
			AND azim = @ZK_azim

			--Here is the INSERT statement
			INSERT INTO  main.me_azim 		
			([location],[call1],[azim],[elev],[dist],[loss],[mdate],[mtime])			
			SELECT [location_azim],[call1_azim],[azim],[elev],[dist],[loss],[mdate_azim],[mtime_azim]
			FROM t_ESLoadRaw 
			WHERE LineNumber = @LineNumber
		END --U

		----IF @rowType = 'CK' AND @cmdType  = 'N' we do nothing (NO CHANGE)

		IF @ZK_cmd != 'A' AND @ZK_cmd != 'D' AND @ZK_cmd != 'U' AND @ZK_cmd != 'N' AND @ZK_cmd != 'B'
		BEGIN			
			SET @ErrorMessage = 'Invalid cmdType for ZK rows in usp_ESUpdate for file '  + @OriginalFileName + ' for row number ' + @LineNumber + ' and cmdType is ' + @ZK_cmd
			RAISERROR (@ErrorMessage, -- Message text.
						@ErrorSeverity, -- Severity.
						@ErrorState -- State.
			)
		END--Invalid cmdType
END --ZK

-- Fetch the next row
    FETCH NEXT FROM getByIDCursor INTO @LineNumber, @rowType, @cmdType, @location_site, @location_ante, @location_chan, @location_azim, @call1_chan, @call1_ante, @call1_azim, @chid, @azim
END

CLOSE getByIDCursor
--CLOSE getByIDCursor2
DEALLOCATE getByIDCursor
--DEALLOCATE getByIDCursor2


--************************************************************************************

EXEC usp_ESUpdateLK @p_Filename, @p_username, @mdate, @mtime --Process LK records at the very end


--We want to make sure there were no errors of any kind here.

IF	@@ERROR != 0  --We have an error!
BEGIN
	ROLLBACK TRAN
END
ELSE
BEGIN
	COMMIT TRAN
END

IF @@ERROR != 0 OR  EXISTS(select * from t_ESLoadRaw where OriginalFileName= @OriginalFileName and Username = @Username and ErrorYN = 'Y')
BEGIN
	UPDATE t_ProcessingFilesListES
	SET ErrorYN = 'Y', UpdatedYN = 'N', ActiveWorkingFileYN = 'N'		
	WHERE OriginalFileName = @p_FileName

	UPDATE t_ESLoadRaw 
	SET ErrorList = ErrorList +  '| Update Error ' + cast(@@ERROR as Varchar(500))
	WHERE OriginalFileName = @p_FileName
END --IF
ELSE
BEGIN
	UPDATE t_ProcessingFilesListES 
	SET UpdatedYN = 'Y'
	WHERE OriginalFileName = @p_FileName
END --Else 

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



BEGIN TRAN

UPDATE main.me_site
SET mdate = @mdate
where len(mdate) = 0

UPDATE main.me_site
SET mtime = @mtime
where len(mtime) = 0

UPDATE main.me_ante
SET mdate = @mdate
where len(mdate) = 0

UPDATE main.me_ante
SET mtime = @mtime
where len(mtime) = 0

UPDATE main.me_chan
SET mdate = @mdate
WHERE len(mdate) = 0

UPDATE main.me_chan
SET mtime = @mtime
WHERE len(mtime) = 0

UPDATE main.me_azim
SET mtime = @mtime
where len(mtime) = 0

UPDATE main.me_azim
SET mdate = @mdate
WHERE len(mdate) = 0

COMMIT TRAN




END --Proc
GO

ALTER AUTHORIZATION ON [dbo].[usp_ESUpdate] TO SCHEMA OWNER;
GO

