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

