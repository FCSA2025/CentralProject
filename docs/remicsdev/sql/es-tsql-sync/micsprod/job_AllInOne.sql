/*
ESLoad - Production - AllInOne (prepared sync).

Paths (saner RelInbox tree, parallel to TSFiles\RelInbox):
  Inbox:     \\10.0.0.104\d$\updates\ESFiles\RelInbox
  Completed: \\10.0.0.104\d$\updates\ESFiles\RelInbox\RelCompleted
  Dev mirror (optional): \\10.0.0.39\d$\updates\ESFiles\RelInbox

Minor proc fixes to apply with this job (same host DB micsprod):
  - usp_ESSelect: quoted dir + access-denied filter + underscore username guard
  - usp_ESImport: [micsprod].[dbo].t_ESLoadRaw -> [dbo].t_ESLoadRaw

Website Transfer for classic T-SQL ES must drop into RelInbox (not primary\UnprocessedESFiles).
Rewrite MeUpdate keeps primary\UnprocessedESFiles.

Do NOT apply on PRODSQL until directories exist and Transfer path is switched.
*/

--***************** JOB STEP 1 ********************
DECLARE @p_Directory varchar(510)
DECLARE @p_FileNameLoaded varchar(510)
DECLARE @Acode varchar(12)
DECLARE @SuccessYN char(1) = 'Y'
DECLARE @Username varchar(125) = 'FCSA'
DECLARE @ErrorMessage VARCHAR(4000)
DECLARE @ErrorSeverity INT = 16
DECLARE @ErrorState INT = 1

SET @p_Directory = '\\10.0.0.104\d$\updates\ESFiles\RelInbox'

EXEC usp_ESSelect @p_Directory, @Username, @p_FileNameLoaded OUTPUT

IF @p_FileNameLoaded IS Null
BEGIN
	SET @ErrorMessage = 'We had no file in the Select(1) step of the ES load job on file or we already had an activeWorkingFile ' + isNull(@p_FileNameLoaded, 'No File to Load')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

--***************** JOB STEP 2 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = SelectedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

IF @SuccessYN = 'Y'
BEGIN
	DELETE FROM t_ESLoadRaw WHERE Username = @Username AND OriginalFileName = @p_FileNameLoaded
	EXEC usp_ESLoad @p_Directory, @p_FileNameLoaded
END
ELSE
BEGIN
	SET @ErrorMessage = 'We had an error in the Load(2) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

--***************** JOB STEP 3 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = SelectedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

IF @SuccessYN = 'Y'
BEGIN
	EXEC usp_ESImport @p_FileNameLoaded, @Username
END
ELSE
BEGIN
	SET @ErrorMessage = 'We had an error in the Insert(3) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

--***************** JOB STEP 4 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = ImportedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

IF @SuccessYN = 'Y'
BEGIN
	EXEC usp_ESValidate @p_FileNameLoaded, @Username, @SuccessYN OUTPUT
END
ELSE
BEGIN
	SET @ErrorMessage = 'We had an error in the Import (3) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = ValidatedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

IF @SuccessYN = 'N'
BEGIN
	SET @ErrorMessage = 'We had an error in the Validate(4) bottom step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File') + ' for user ' + isNull(@Username, 'Unknown User') + '.'
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = 'N' WHERE ActiveWorkingFileYN = 'Y'
END

--***************** JOB STEP 5 ********************
IF @SuccessYN = 'Y'
BEGIN
	SELECT @p_FileNameLoaded = OriginalFilename, @Username = Username, @SuccessYN = ValidatedYN
	FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

	IF @SuccessYN = 'Y'
	BEGIN
		EXEC usp_ESUpdate @p_FileNameLoaded, @Username
	END
	ELSE
	BEGIN
		SET @ErrorMessage = 'We had an error in the update(5) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File') + ' for user ' + isNull(@Username, 'Unknown User') + '.'
		RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
		UPDATE t_ProcessingFilesListES
		SET ActiveWorkingFileYN = 'N' WHERE ActiveWorkingFileYN = 'Y'
	END
END

--***************** JOB STEP 6 ********************
SELECT @SuccessYN = UpdatedYN FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

IF @SuccessYN = 'Y'
BEGIN
	UPDATE t_ProcessingFilesListES
	SET CompletedDate = GETDATE(), ErrorYN = 'N'
	WHERE ActiveWorkingFileYN = 'Y'
END
ELSE
BEGIN
	SET @ErrorMessage = 'We had an error in the output(6) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = 'N' WHERE ActiveWorkingFileYN = 'Y'
END

--***************** JOB STEP 7 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = UpdatedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = 'Y'

IF @SuccessYN = 'Y'
BEGIN
	EXEC usp_ESComplete @p_FileNameLoaded, @Username
END
ELSE
BEGIN
	SET @ErrorMessage = 'We had an error in the compltion(7) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

SELECT @SuccessYN = CompletedYN
FROM t_ProcessingFilesListES
WHERE OriginalFilename = @p_FileNameLoaded
AND ID = (SELECT MAX(ID) FROM t_ProcessingFilesListES)

IF @SuccessYN = 'Y'
BEGIN
	DECLARE @Source Varchar(2055) = 'copy "\\10.0.0.104\d$\updates\ESFiles\RelInbox\' + @p_FileNameLoaded + '" '
	DECLARE @Destination Varchar(2055) = '"\\10.0.0.104\d$\updates\ESFiles\RelInbox\RelCompleted\' + @p_FileNameLoaded + '"'
	DECLARE @SQLCopyCommand Varchar(4300) = @Source + @Destination
	EXEC master..xp_cmdshell @SQLCopyCommand

	-- Optional: mirror completed classic ES into remicsdev RelInbox (skip if already present).
	DECLARE @DevEsInbox Varchar(2055) = '\\10.0.0.39\d$\updates\ESFiles\RelInbox\' + @p_FileNameLoaded
	DECLARE @SQLCopyDev Varchar(4300) =
		'if not exist "' + @DevEsInbox + '" copy "\\10.0.0.104\d$\updates\ESFiles\RelInbox\' + @p_FileNameLoaded + '" "' + @DevEsInbox + '"'
	EXEC master..xp_cmdshell @SQLCopyDev

	DECLARE @SQLDelCommand Varchar(4300) = 'del "\\10.0.0.104\d$\updates\ESFiles\RelInbox\' + @p_FileNameLoaded + '"'
	EXEC master..xp_cmdshell @SQLDelCommand

	DELETE FROM t_ESLoadRaw WHERE OriginalFileName = @p_FileNameLoaded AND Username = @Username

	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = 'N' WHERE ActiveWorkingFileYN = 'Y'
END
ELSE
BEGIN
	SET @ErrorMessage = 'We had an error late in the compltion(7) step of the ES load job on file ' + isNull(@p_FileNameLoaded, 'Unknown File')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = 'N' WHERE ActiveWorkingFileYN = 'Y'
END
