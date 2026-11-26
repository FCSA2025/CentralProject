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
