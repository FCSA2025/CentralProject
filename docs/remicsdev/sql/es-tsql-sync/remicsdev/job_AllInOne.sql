/*
ProcessESFileSQL - remicsdev AllInOne (synced with prod ESLoad - Production - AllInOne).

Paths (saner RelInbox tree, parallel to TSFiles\RelInbox):
  Inbox:     \\IIS-REMICS-PROD\Updates\ESFiles\RelInbox
  Completed: \\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\RelCompleted

Rewrite MeUpdate continues to use D:\updates\primary\UnprocessedESFiles (separate tree).

Apply via scripts\Deploy-RemicsDevEsTsqlSync.ps1 (drops/recreates job ProcessESFileSQL, disabled by default).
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

SET @p_Directory = '\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox'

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
	DECLARE @Source Varchar(2055) = 'copy "\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\' + @p_FileNameLoaded + '" '
	DECLARE @Destination Varchar(2055) = '"\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\RelCompleted\' + @p_FileNameLoaded + '"'
	DECLARE @SQLCopyCommand Varchar(4300) = @Source + @Destination
	EXEC master..xp_cmdshell @SQLCopyCommand

	DECLARE @SQLDelCommand Varchar(4300) = 'del "\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\' + @p_FileNameLoaded + '"'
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
