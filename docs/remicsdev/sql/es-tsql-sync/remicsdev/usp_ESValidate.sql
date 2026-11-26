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

