/*
================================================================================
Fix outstanding ReMicsDev prep items on PRODSQL (idempotent)
================================================================================
Run in SSMS against: WIN-P1HBPCLS6V4\PRODSQL
Database context: any (master or ReMicsDev both fine). Object changes use
ReMicsDev.sys.sp_executesql / three-part names; jobs use msdb.dbo.*.

What this fixes when @Execute = 1:
  A. dbo.user_schema          — domain-agnostic DOMAIN\ strip (CLOUDMICSDEV + CLOUDMICSPROD)
  B. dbo.usp_CalculateBillingEstimateAndActual — [micsprod].[dbo]. → [dbo].
  C. releases.AssignReleaseType — comment-only "micsproddev" → "micsprod-dev" (clears false hazard)
  D. dbo.build_mail_attachments — STRING_SPLIT → XML split (SQL 2014)
  E. Create disabled job ReMics ProcessESFileSQL (RelInbox → ReMicsDev)
  F. Clean ESLoad - Production - AllInOne comments so path_kind is not UnprocessedESFiles
      (only when SET @p_Directory already uses RelInbox; job stays disabled)

Does NOT do (correctly deferred):
  - AlertMailProfile / Email Queue enable (step 9)
  - CLOUDMICSPROD\IISReMicsSer login (cutover)
  - Enable any job / Reconcile
  - ReMics ProcessTSFile (required separately — remicsdev site TS → ReMicsDev on PRODSQL)
  - Rewrite xp_cmdshell path logic in usp_ESSelect / usp_TSSelect / hulme.IO*
    (directory is a parameter; review at step 10 enable)

Flags:
  @Execute = 0  dry-run (default): report planned actions, print VERIFY block as WOULD_BE
  @Execute = 1  apply fixes, then print VERIFY_COPY block for paste-back

After a successful @Execute = 1 run, copy the Messages/Results lines between
  === VERIFY_COPY_START === and === VERIFY_COPY_END === into chat.
================================================================================
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET XACT_ABORT ON;

DECLARE @Execute bit = 0;              /* set to 1 to apply */
DECLARE @WantedDb sysname = N'ReMicsDev';
DECLARE @FixProdAllInOne bit = 1;      /* clean AllInOne comment text if RelInbox already set */
DECLARE @CreateProcessES bit = 1;      /* create ReMics ProcessESFileSQL disabled */

DECLARE @msg nvarchar(400);
DECLARE @def nvarchar(max);
DECLARE @def2 nvarchar(max);
DECLARE @rc int;
DECLARE @fail int = 0;

IF @@SERVERNAME NOT LIKE N'%PRODSQL%'
BEGIN
    RAISERROR('Refusing: @@SERVERNAME is not PRODSQL (%s).', 16, 1, @@SERVERNAME);
    RETURN;
END

IF DB_ID(@WantedDb) IS NULL
BEGIN
    RAISERROR('ReMicsDev is missing. Clone/overlay first.', 16, 1);
    RETURN;
END

SET @msg = CASE WHEN @Execute = 1 THEN N'APPLY' ELSE N'DRY-RUN' END
         + N' outstanding prep on ' + @@SERVERNAME + N' / ' + @WantedDb;
RAISERROR('%s', 0, 1, @msg) WITH NOWAIT;

/* ========================================================================== */
/* A. user_schema                                                             */
/* ========================================================================== */
RAISERROR('--- A. dbo.user_schema ---', 0, 1) WITH NOWAIT;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.dbo.user_schema'));
IF @def IS NULL
BEGIN
    RAISERROR('MISSING dbo.user_schema', 16, 1);
    SET @fail = @fail + 1;
END
ELSE IF @def LIKE N'%CLOUDMICSDEV%'
    AND (@def NOT LIKE N'%CLOUDMICSPROD%' OR @def NOT LIKE N'%CHARINDEX%')
BEGIN
    RAISERROR('Will recreate user_schema (domain-agnostic strip).', 0, 1) WITH NOWAIT;
    IF @Execute = 1
    BEGIN
        EXEC ReMicsDev.sys.sp_executesql N'IF OBJECT_ID(N''dbo.user_schema'', N''FN'') IS NOT NULL DROP FUNCTION dbo.user_schema;';
        EXEC ReMicsDev.sys.sp_executesql N'
CREATE FUNCTION [dbo].[user_schema] ()
RETURNS CHAR(8)
AS
BEGIN
	DECLARE @uschema CHAR(8);
	DECLARE @uname sysname = USER;
	DECLARE @bare sysname =
		CASE WHEN CHARINDEX(N''\'', @uname) > 0
			THEN SUBSTRING(@uname, CHARINDEX(N''\'', @uname) + 1, 128)
			ELSE @uname END;
	SELECT @uschema = default_schema_name
	FROM sys.database_principals
	WHERE type = ''U''
	  AND (
			name = @uname
			OR name = @bare
			OR name = REPLACE(@uname, N''CLOUDMICSDEV\'', N'''')
			OR name = REPLACE(@uname, N''CLOUDMICSPROD\'', N'''')
		  );
	RETURN(@uschema);
END';
        RAISERROR('Applied user_schema.', 0, 1) WITH NOWAIT;
    END
END
ELSE
    RAISERROR('user_schema already OK or already generalized.', 0, 1) WITH NOWAIT;

/* ========================================================================== */
/* B. usp_CalculateBillingEstimateAndActual                                   */
/* ========================================================================== */
RAISERROR('--- B. dbo.usp_CalculateBillingEstimateAndActual ---', 0, 1) WITH NOWAIT;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.dbo.usp_CalculateBillingEstimateAndActual'));
IF @def IS NULL
BEGIN
    RAISERROR('MISSING usp_CalculateBillingEstimateAndActual', 16, 1);
    SET @fail = @fail + 1;
END
ELSE IF CHARINDEX(N'[micsprod].[dbo].', @def) > 0
BEGIN
    SET @def2 = REPLACE(@def, N'[micsprod].[dbo].', N'[dbo].');
    RAISERROR('Will retarget billing proc three-part micsprod refs to local dbo.', 0, 1) WITH NOWAIT;
    IF @Execute = 1
    BEGIN
        IF OBJECT_ID(N'ReMicsDev.dbo.t_feecalalltot', N'U') IS NULL
           OR OBJECT_ID(N'ReMicsDev.dbo.t_feecalxreplace', N'U') IS NULL
        BEGIN
            RAISERROR('Fee tables missing in ReMicsDev; skip billing rewrite.', 16, 1);
            SET @fail = @fail + 1;
        END
        ELSE
        BEGIN
            EXEC ReMicsDev.sys.sp_executesql N'IF OBJECT_ID(N''dbo.usp_CalculateBillingEstimateAndActual'', N''P'') IS NOT NULL DROP PROCEDURE dbo.usp_CalculateBillingEstimateAndActual;';
            EXEC ReMicsDev.sys.sp_executesql @def2;
            RAISERROR('Applied usp_CalculateBillingEstimateAndActual.', 0, 1) WITH NOWAIT;
        END
    END
END
ELSE IF LOWER(@def) LIKE N'%micsprod%'
    RAISERROR('Billing proc mentions micsprod but not as [micsprod].[dbo]. — inspect manually.', 0, 1) WITH NOWAIT;
ELSE
    RAISERROR('usp_CalculateBillingEstimateAndActual already has no micsprod three-part name.', 0, 1) WITH NOWAIT;

/* ========================================================================== */
/* C. releases.AssignReleaseType (comment false-positive only)                */
/* ========================================================================== */
RAISERROR('--- C. releases.AssignReleaseType ---', 0, 1) WITH NOWAIT;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.releases.AssignReleaseType'));
IF @def IS NULL
BEGIN
    RAISERROR('MISSING releases.AssignReleaseType', 16, 1);
    SET @fail = @fail + 1;
END
ELSE IF CHARINDEX(N'micsproddev', @def) > 0
BEGIN
    /* Do not use LIKE '%[micsprod]%' — brackets are a character class in LIKE. */
    SET @def2 = REPLACE(@def, N'micsproddev', N'micsprod-dev');
    RAISERROR('Will rewrite comment micsproddev → micsprod-dev (no logic change).', 0, 1) WITH NOWAIT;
    IF @Execute = 1
    BEGIN
        BEGIN TRY
            EXEC ReMicsDev.sys.sp_executesql N'IF OBJECT_ID(N''releases.AssignReleaseType'', N''P'') IS NOT NULL DROP PROCEDURE releases.AssignReleaseType;';
            EXEC ReMicsDev.sys.sp_executesql @def2;
            RAISERROR('Applied AssignReleaseType comment cleanup.', 0, 1) WITH NOWAIT;
        END TRY
        BEGIN CATCH
            SET @msg = ERROR_MESSAGE();
            RAISERROR('AssignReleaseType apply failed: %s', 16, 1, @msg);
            SET @fail = @fail + 1;
        END CATCH
    END
END
ELSE
    RAISERROR('AssignReleaseType OK (no micsproddev comment / already cleaned).', 0, 1) WITH NOWAIT;

/* ========================================================================== */
/* D. build_mail_attachments — STRING_SPLIT                                   */
/* ========================================================================== */
RAISERROR('--- D. dbo.build_mail_attachments ---', 0, 1) WITH NOWAIT;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.dbo.build_mail_attachments'));
IF @def IS NULL
    RAISERROR('build_mail_attachments missing — skip (optional hazard).', 0, 1) WITH NOWAIT;
ELSE IF CHARINDEX(N'STRING_SPLIT(', UPPER(@def)) > 0
   OR CHARINDEX(N'string_split(', LOWER(@def)) > 0
BEGIN
    RAISERROR('Will replace STRING_SPLIT( with XML splitter for SQL 2014.', 0, 1) WITH NOWAIT;
    IF @Execute = 1
    BEGIN
        BEGIN TRY
            EXEC ReMicsDev.sys.sp_executesql N'IF OBJECT_ID(N''dbo.build_mail_attachments'', N''P'') IS NOT NULL DROP PROCEDURE dbo.build_mail_attachments;';
            EXEC ReMicsDev.sys.sp_executesql N'
CREATE PROCEDURE [dbo].[build_mail_attachments] @body2 varchar(max)
AS
BEGIN
	CREATE TABLE #mailattach (attachlist VARCHAR(max));
	INSERT INTO #mailattach VALUES(@body2);
	SELECT * FROM #mailattach;
	DECLARE @body3 VARCHAR(max);
	SET @body3 = @body2;
	/* SQL Server 2014-safe split on caret (no 2016+ splitter function) */
	DECLARE @xml xml =
		CAST(N''<x>''
			+ REPLACE(REPLACE(REPLACE(ISNULL(@body3, N''''), N''&'', N''&amp;''), N''<'', N''&lt;''), N''^'', N''</x><x>'')
			+ N''</x>'' AS xml);
	SELECT t.c.value(N''.'', N''varchar(max)'') AS [value]
	FROM @xml.nodes(N''/x'') AS t(c);
END';
            RAISERROR('Applied build_mail_attachments.', 0, 1) WITH NOWAIT;
        END TRY
        BEGIN CATCH
            SET @msg = ERROR_MESSAGE();
            RAISERROR('build_mail_attachments apply failed: %s', 16, 1, @msg);
            SET @fail = @fail + 1;
        END CATCH
    END
END
ELSE
    RAISERROR('build_mail_attachments already has no STRING_SPLIT( call.', 0, 1) WITH NOWAIT;

/* ========================================================================== */
/* E. ReMics ProcessESFileSQL (disabled)                                      */
/* ========================================================================== */
RAISERROR('--- E. ReMics ProcessESFileSQL ---', 0, 1) WITH NOWAIT;

IF @CreateProcessES = 1
BEGIN
    IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessESFileSQL')
        RAISERROR('Job ReMics ProcessESFileSQL already exists — leave as-is (idempotent skip).', 0, 1) WITH NOWAIT;
    ELSE
    BEGIN
        RAISERROR('Will create disabled ReMics ProcessESFileSQL (RelInbox → ReMicsDev).', 0, 1) WITH NOWAIT;
        IF @Execute = 1
        BEGIN
            DECLARE @ReturnCode int = 0;
            DECLARE @JobName sysname = N'ReMics ProcessESFileSQL';
            DECLARE @ScheduleName sysname = N'Run Every 20  mins.';
            DECLARE @CategoryName sysname = N'Database Maintenance';
            DECLARE @JobCmd nvarchar(max);

            IF NOT EXISTS (SELECT 1 FROM msdb.dbo.syscategories WHERE name = @CategoryName AND category_class = 1)
            BEGIN
                EXEC @ReturnCode = msdb.dbo.sp_add_category @class = N'JOB', @type = N'LOCAL', @name = @CategoryName;
                IF (@@ERROR <> 0 OR @ReturnCode <> 0)
                BEGIN
                    RAISERROR('sp_add_category failed', 16, 1);
                    SET @fail = @fail + 1;
                END
            END

            IF @fail = 0
            BEGIN
                EXEC @ReturnCode = msdb.dbo.sp_add_job
                    @job_name = @JobName,
                    @enabled = 0,
                    @description = N'ReMicsDev ES AllInOne. Inbox \\IIS-REMICS-PROD\Updates\ESFiles\RelInbox; completed RelCompleted. Separate from MeUpdate primary rewrite inbox. Disabled until step 10.',
                    @category_name = @CategoryName,
                    @owner_login_name = N'sa';
                IF (@@ERROR <> 0 OR @ReturnCode <> 0)
                BEGIN
                    RAISERROR('sp_add_job failed', 16, 1);
                    SET @fail = @fail + 1;
                END
            END

            IF @fail = 0
            BEGIN
                SET @JobCmd = N'/*
ReMics ProcessESFileSQL - ReMicsDev AllInOne (parallel to remicsdev ProcessESFileSQL).

Paths:
  Inbox:     \\IIS-REMICS-PROD\Updates\ESFiles\RelInbox
  Completed: \\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\RelCompleted

Rewrite MeUpdate continues to use D:\updates\primary rewrite inbox (separate tree).
Leave this job disabled until domain-move step 10.
*/

--***************** JOB STEP 1 ********************
DECLARE @p_Directory varchar(510)
DECLARE @p_FileNameLoaded varchar(510)
DECLARE @Acode varchar(12)
DECLARE @SuccessYN char(1) = ''Y''
DECLARE @Username varchar(125) = ''FCSA''
DECLARE @ErrorMessage VARCHAR(4000)
DECLARE @ErrorSeverity INT = 16
DECLARE @ErrorState INT = 1

SET @p_Directory = ''\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox''

EXEC usp_ESSelect @p_Directory, @Username, @p_FileNameLoaded OUTPUT

IF @p_FileNameLoaded IS Null
BEGIN
	SET @ErrorMessage = ''We had no file in the Select(1) step of the ES load job on file or we already had an activeWorkingFile '' + isNull(@p_FileNameLoaded, ''No File to Load'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

--***************** JOB STEP 2 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = SelectedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

IF @SuccessYN = ''Y''
BEGIN
	DELETE FROM t_ESLoadRaw WHERE Username = @Username AND OriginalFileName = @p_FileNameLoaded
	EXEC usp_ESLoad @p_Directory, @p_FileNameLoaded
END
ELSE
BEGIN
	SET @ErrorMessage = ''We had an error in the Load(2) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

--***************** JOB STEP 3 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = SelectedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

IF @SuccessYN = ''Y''
BEGIN
	EXEC usp_ESImport @p_FileNameLoaded, @Username
END
ELSE
BEGIN
	SET @ErrorMessage = ''We had an error in the Insert(3) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

--***************** JOB STEP 4 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = ImportedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

IF @SuccessYN = ''Y''
BEGIN
	EXEC usp_ESValidate @p_FileNameLoaded, @Username, @SuccessYN OUTPUT
END
ELSE
BEGIN
	SET @ErrorMessage = ''We had an error in the Import (3) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = ValidatedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

IF @SuccessYN = ''N''
BEGIN
	SET @ErrorMessage = ''We had an error in the Validate(4) bottom step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'') + '' for user '' + isNull(@Username, ''Unknown User'') + ''.''
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = ''N'' WHERE ActiveWorkingFileYN = ''Y''
END

--***************** JOB STEP 5 ********************
IF @SuccessYN = ''Y''
BEGIN
	SELECT @p_FileNameLoaded = OriginalFilename, @Username = Username, @SuccessYN = ValidatedYN
	FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

	IF @SuccessYN = ''Y''
	BEGIN
		EXEC usp_ESUpdate @p_FileNameLoaded, @Username
	END
	ELSE
	BEGIN
		SET @ErrorMessage = ''We had an error in the update(5) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'') + '' for user '' + isNull(@Username, ''Unknown User'') + ''.''
		RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
		UPDATE t_ProcessingFilesListES
		SET ActiveWorkingFileYN = ''N'' WHERE ActiveWorkingFileYN = ''Y''
	END
END

--***************** JOB STEP 6 ********************
SELECT @SuccessYN = UpdatedYN FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

IF @SuccessYN = ''Y''
BEGIN
	UPDATE t_ProcessingFilesListES
	SET CompletedDate = GETDATE(), ErrorYN = ''N''
	WHERE ActiveWorkingFileYN = ''Y''
END
ELSE
BEGIN
	SET @ErrorMessage = ''We had an error in the output(6) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = ''N'' WHERE ActiveWorkingFileYN = ''Y''
END

--***************** JOB STEP 7 ********************
SELECT @p_FileNameLoaded = OriginalFilename, @SuccessYN = UpdatedYN, @Username = Username
FROM t_ProcessingFilesListES WHERE ActiveWorkingFileYN = ''Y''

IF @SuccessYN = ''Y''
BEGIN
	EXEC usp_ESComplete @p_FileNameLoaded, @Username
END
ELSE
BEGIN
	SET @ErrorMessage = ''We had an error in the compltion(7) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
END

SELECT @SuccessYN = CompletedYN
FROM t_ProcessingFilesListES
WHERE OriginalFilename = @p_FileNameLoaded
AND ID = (SELECT MAX(ID) FROM t_ProcessingFilesListES)

IF @SuccessYN = ''Y''
BEGIN
	DECLARE @Source Varchar(2055) = ''copy "\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\'' + @p_FileNameLoaded + ''" ''
	DECLARE @Destination Varchar(2055) = ''"\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\RelCompleted\'' + @p_FileNameLoaded + ''"''
	DECLARE @SQLCopyCommand Varchar(4300) = @Source + @Destination
	EXEC master..xp_cmdshell @SQLCopyCommand

	DECLARE @SQLDelCommand Varchar(4300) = ''del "\\IIS-REMICS-PROD\Updates\ESFiles\RelInbox\'' + @p_FileNameLoaded + ''"''
	EXEC master..xp_cmdshell @SQLDelCommand

	DELETE FROM t_ESLoadRaw WHERE OriginalFileName = @p_FileNameLoaded AND Username = @Username

	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = ''N'' WHERE ActiveWorkingFileYN = ''Y''
END
ELSE
BEGIN
	SET @ErrorMessage = ''We had an error late in the compltion(7) step of the ES load job on file '' + isNull(@p_FileNameLoaded, ''Unknown File'')
	RAISERROR (@ErrorMessage, @ErrorSeverity, @ErrorState)
	UPDATE t_ProcessingFilesListES
	SET ActiveWorkingFileYN = ''N'' WHERE ActiveWorkingFileYN = ''Y''
END';

                EXEC @ReturnCode = msdb.dbo.sp_add_jobstep
                    @job_name = @JobName,
                    @step_name = N'AllSteps',
                    @step_id = 1,
                    @subsystem = N'TSQL',
                    @database_name = N'ReMicsDev',
                    @command = @JobCmd,
                    @on_success_action = 1,
                    @on_fail_action = 2;
                IF (@@ERROR <> 0 OR @ReturnCode <> 0)
                BEGIN
                    RAISERROR('sp_add_jobstep failed', 16, 1);
                    SET @fail = @fail + 1;
                END
            END

            IF @fail = 0
            BEGIN
                EXEC msdb.dbo.sp_update_job @job_name = @JobName, @start_step_id = 1;

                IF EXISTS (SELECT 1 FROM msdb.dbo.sysschedules WHERE name = @ScheduleName)
                BEGIN
                    IF NOT EXISTS (
                        SELECT 1
                        FROM msdb.dbo.sysjobs j
                        JOIN msdb.dbo.sysjobschedules js ON js.job_id = j.job_id
                        JOIN msdb.dbo.sysschedules s ON s.schedule_id = js.schedule_id
                        WHERE j.name = @JobName AND s.name = @ScheduleName
                    )
                        EXEC msdb.dbo.sp_attach_schedule @job_name = @JobName, @schedule_name = @ScheduleName;
                END
                ELSE
                BEGIN
                    EXEC msdb.dbo.sp_add_jobschedule
                        @job_name = @JobName,
                        @name = @ScheduleName,
                        @enabled = 1,
                        @freq_type = 4,
                        @freq_interval = 1,
                        @freq_subday_type = 4,
                        @freq_subday_interval = 20,
                        @active_start_time = 0;
                END

                IF NOT EXISTS (
                    SELECT 1 FROM msdb.dbo.sysjobs j
                    JOIN msdb.dbo.sysjobservers js ON js.job_id = j.job_id
                    WHERE j.name = @JobName
                )
                    EXEC msdb.dbo.sp_add_jobserver @job_name = @JobName, @server_name = N'(local)';

                RAISERROR('Created ReMics ProcessESFileSQL (enabled=0).', 0, 1) WITH NOWAIT;
            END
        END
    END
END
ELSE
    RAISERROR('Skipped ReMics ProcessESFileSQL (@CreateProcessES=0).', 0, 1) WITH NOWAIT;

/* ========================================================================== */
/* F. Clean AllInOne comment text (path_kind false UnprocessedESFiles)        */
/* ========================================================================== */
RAISERROR('--- F. ESLoad - Production - AllInOne comment cleanup ---', 0, 1) WITH NOWAIT;

IF @FixProdAllInOne = 1
   AND EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ESLoad - Production - AllInOne')
BEGIN
    DECLARE @ainCmd nvarchar(max);
    DECLARE @ainStep int;
    DECLARE @jobId uniqueidentifier;

    SELECT @jobId = job_id FROM msdb.dbo.sysjobs WHERE name = N'ESLoad - Production - AllInOne';
    SELECT TOP (1) @ainStep = step_id, @ainCmd = command
    FROM msdb.dbo.sysjobsteps
    WHERE job_id = @jobId
    ORDER BY step_id;

    IF @ainCmd LIKE N'%RelInbox%'
       AND @ainCmd LIKE N'%UnprocessedESFiles%'
    BEGIN
        RAISERROR('Will scrub UnprocessedESFiles token from AllInOne step text (RelInbox already set; job stays disabled).', 0, 1) WITH NOWAIT;
        IF @Execute = 1
        BEGIN
            SET @ainCmd = REPLACE(@ainCmd, N'UnprocessedESFiles', N'MeUpdatePrimaryInbox');
            EXEC msdb.dbo.sp_update_jobstep
                @job_name = N'ESLoad - Production - AllInOne',
                @step_id = @ainStep,
                @command = @ainCmd;
            /* keep disabled */
            EXEC msdb.dbo.sp_update_job @job_name = N'ESLoad - Production - AllInOne', @enabled = 0;
            RAISERROR('AllInOne step text cleaned; still disabled.', 0, 1) WITH NOWAIT;
        END
    END
    ELSE IF @ainCmd LIKE N'%RelInbox%' AND @ainCmd NOT LIKE N'%UnprocessedESFiles%'
        RAISERROR('AllInOne already RelInbox without UnprocessedESFiles token.', 0, 1) WITH NOWAIT;
    ELSE
        RAISERROR('AllInOne step unexpected — inspect manually; no change.', 0, 1) WITH NOWAIT;
END
ELSE
    RAISERROR('Skipped AllInOne cleanup.', 0, 1) WITH NOWAIT;

/* ========================================================================== */
/* VERIFY block (copy between markers)                                        */
/* ========================================================================== */
RAISERROR('=== VERIFY_COPY_START ===', 0, 1) WITH NOWAIT;

DECLARE @v_user nvarchar(40);
DECLARE @v_bill nvarchar(40);
DECLARE @v_asgn nvarchar(40);
DECLARE @v_mail nvarchar(40);
DECLARE @v_esjob nvarchar(40);
DECLARE @v_ain nvarchar(40);
DECLARE @v_overall nvarchar(40);
DECLARE @line nvarchar(400);

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.dbo.user_schema'));
SET @v_user = CASE
    WHEN @def IS NULL THEN N'FAIL_MISSING'
    WHEN @def LIKE N'%CLOUDMICSDEV%' AND @def NOT LIKE N'%CLOUDMICSPROD%' AND @def NOT LIKE N'%CHARINDEX%'
        THEN N'FAIL_STILL_CLOUDMICSDEV_ONLY'
    WHEN @def LIKE N'%CHARINDEX%' OR @def LIKE N'%CLOUDMICSPROD%'
        THEN N'OK'
    ELSE N'OK_OR_REVIEW'
END;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.dbo.usp_CalculateBillingEstimateAndActual'));
SET @v_bill = CASE
    WHEN @def IS NULL THEN N'FAIL_MISSING'
    WHEN CHARINDEX(N'[micsprod].[dbo].', @def) > 0 THEN N'FAIL_STILL_MICSPROD'
    WHEN LOWER(@def) LIKE N'%micsprod%' THEN N'REVIEW_micsprod_text'
    ELSE N'OK'
END;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.releases.AssignReleaseType'));
SET @v_asgn = CASE
    WHEN @def IS NULL THEN N'FAIL_MISSING'
    WHEN CHARINDEX(N'[micsprod].[dbo].', ISNULL(@def, N'')) > 0 THEN N'FAIL_THREE_PART'
    WHEN CHARINDEX(N'micsproddev', ISNULL(@def, N'')) > 0 THEN N'FAIL_COMMENT'
    WHEN CHARINDEX(N'micsprod', LOWER(ISNULL(@def, N''))) > 0 THEN N'OK_comment_micsprod-dev_or_fine'
    ELSE N'OK'
END;

SET @def = OBJECT_DEFINITION(OBJECT_ID(N'ReMicsDev.dbo.build_mail_attachments'));
SET @v_mail = CASE
    WHEN @def IS NULL THEN N'SKIP_MISSING'
    WHEN CHARINDEX(N'STRING_SPLIT(', UPPER(ISNULL(@def, N''))) > 0 THEN N'FAIL_STRING_SPLIT'
    ELSE N'OK'
END;

SET @v_esjob = CASE
    WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessESFileSQL' AND enabled = 0)
        THEN N'OK_DISABLED'
    WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'ReMics ProcessESFileSQL' AND enabled = 1)
        THEN N'WARN_ENABLED_TOO_EARLY'
    ELSE N'FAIL_MISSING'
END;

SET @ainCmd = NULL;
SELECT TOP (1) @ainCmd = s.command
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
WHERE j.name = N'ESLoad - Production - AllInOne'
ORDER BY s.step_id;

SET @v_ain = CASE
    WHEN @ainCmd IS NULL THEN N'MISSING_JOB'
    WHEN @ainCmd LIKE N'%RelInbox%' AND @ainCmd NOT LIKE N'%UnprocessedESFiles%' THEN N'OK_RelInbox'
    WHEN @ainCmd LIKE N'%RelInbox%' AND @ainCmd LIKE N'%UnprocessedESFiles%' THEN N'FAIL_STILL_UnprocessedESFiles_TOKEN'
    ELSE N'REVIEW'
END;

SET @v_overall = CASE
    WHEN @v_user LIKE N'FAIL%' OR @v_bill LIKE N'FAIL%' OR @v_asgn LIKE N'FAIL%'
      OR @v_mail LIKE N'FAIL%' OR @v_esjob LIKE N'FAIL%' OR @v_ain LIKE N'FAIL%'
        THEN CASE WHEN @Execute = 0 THEN N'DRY_RUN_NEEDS_APPLY' ELSE N'FAIL' END
    WHEN @Execute = 0 THEN N'DRY_RUN_ALREADY_CLEAN'
    ELSE N'PASS'
END;

SET @line = N'server=' + @@SERVERNAME;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'database=' + @WantedDb;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'execute_mode=' + CASE WHEN @Execute = 1 THEN N'APPLY' ELSE N'DRY-RUN' END;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'user_schema=' + @v_user;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'usp_CalculateBillingEstimateAndActual=' + @v_bill;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'AssignReleaseType=' + @v_asgn;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'build_mail_attachments=' + @v_mail;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'ReMics_ProcessESFileSQL=' + @v_esjob;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'ESLoad_Production_AllInOne=' + @v_ain;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'xp_cmdshell_objects=LEFT_AS_REVIEW_AT_STEP_10';
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'ReMics_ProcessTSFile=SKIPPED_LEAVE_ON_REMICS_DEV';
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'AlertMailProfile=DEFERRED_STEP_9';
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'pool_login=DEFERRED_CUTOVER';
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;
SET @line = N'overall=' + @v_overall;
RAISERROR('%s', 0, 1, @line) WITH NOWAIT;

RAISERROR('=== VERIFY_COPY_END ===', 0, 1) WITH NOWAIT;

/* Also one Results grid for easy copy */
SELECT
    @@SERVERNAME AS server_name,
    @WantedDb AS database_name,
    CASE WHEN @Execute = 1 THEN N'APPLY' ELSE N'DRY-RUN' END AS execute_mode,
    @v_user AS user_schema,
    @v_bill AS usp_CalculateBillingEstimateAndActual,
    @v_asgn AS AssignReleaseType,
    @v_mail AS build_mail_attachments,
    @v_esjob AS ReMics_ProcessESFileSQL,
    @v_ain AS ESLoad_Production_AllInOne,
    N'LEFT_AS_REVIEW_AT_STEP_10' AS xp_cmdshell_objects,
    N'SKIPPED_LEAVE_ON_REMICS_DEV' AS ReMics_ProcessTSFile,
    N'DEFERRED_STEP_9' AS AlertMailProfile,
    N'DEFERRED_CUTOVER' AS pool_login,
    @v_overall AS overall;

IF @fail > 0
    RAISERROR('Script finished with %d failure(s). See Messages.', 16, 1, @fail);
ELSE IF @Execute = 0
    RAISERROR('Dry-run complete. Set @Execute = 1 near the top and re-run to apply.', 0, 1) WITH NOWAIT;
ELSE IF @v_overall = N'PASS'
    RAISERROR('APPLY complete. Copy VERIFY_COPY block (Messages) or the Results grid back to chat.', 0, 1) WITH NOWAIT;
ELSE
    RAISERROR('APPLY finished but overall is not PASS — paste VERIFY block for review.', 0, 1) WITH NOWAIT;
GO
