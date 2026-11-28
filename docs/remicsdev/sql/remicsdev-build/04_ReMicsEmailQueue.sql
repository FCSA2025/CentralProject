/*
  Create the ReMics mail job on production.

  Where:  SSMS on WIN-P1HBPCLS6V4\PRODSQL (SQL Server 2014).
  Writes: one disabled SQL Agent job, ReMics Email Queue.
          The step runs in ReMicsDev and sends adm.t_EmailQueue_local.
          The step text is the development job Email Queue Local.
          Schedule: every 2 minutes. The job stays disabled, so the
          schedule does not send mail until @EnableJob = 1.

  This script does not create AlertMailProfile and does not send mail
  on the first run. Leave the flags below as they are. The result grid
  shows whether the profile exists and which rows are still unsent.

  Test, after AlertMailProfile exists:
    1. Set @InsertTestRow = 1 and run. That inserts one row to
       jscott@fcsa.ca with no attachment.
    2. Set @InsertTestRow = 0 and @StartJob = 1 and run. The job starts
       once. It refuses to start when any unsent row is not that test
       message.
    3. Confirm sentYN = Y on that row and that one message arrived.
       Set @EnableJob = 1 only when every 2 minutes should send the queue.

  A later run with the flags at 0 updates the step and leaves the job
  disabled.
*/
SET NOCOUNT ON;

DECLARE @ProdServer sysname = N'WIN-P1HBPCLS6V4\PRODSQL';
DECLARE @JobName sysname = N'ReMics Email Queue';
DECLARE @ScheduleName sysname = N'ReMics Every 2 minutes';
DECLARE @DbName sysname = N'ReMicsDev';
DECLARE @ProfileName sysname = N'AlertMailProfile';
DECLARE @TestTo nvarchar(500) = N'jscott@fcsa.ca';
DECLARE @TestSubject nvarchar(200) = N'ReMics Email Queue test';
DECLARE @EnableJob bit = 0;
DECLARE @InsertTestRow bit = 0;
DECLARE @StartJob bit = 0;

DECLARE @cmd nvarchar(max);
DECLARE @jobId uniqueidentifier;
DECLARE @profileExists bit;

SET @cmd = N'-- SQL Agent job step: Mail Files Local (ReMics Email Queue)
-- ReMicsDev on WIN-P1HBPCLS6V4\PRODSQL. Reads adm.t_EmailQueue_local.
-- Attachment paths: \\IIS-REMICS-PROD\MicsEmailStaging\... or \\IIS-REMICS-PROD\REMICS-D\Inetpub\remicsdev\...
-- A path that names EC2AMAZ-2013EDB or 10.0.0.67 is allowed under \MicsEmailStaging\ or \Inetpub\remicsdev\.
-- Schedule: every 2 minutes. Profile: AlertMailProfile. Created disabled.

SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

DECLARE @MaxPerRun INT;
SET @MaxPerRun = 10;

DECLARE
    @mail_sequence     INT               = NULL,
    @mailFrom          NVARCHAR(50)      = NULL,
    @mailTo            NVARCHAR(500)     = NULL,
    @mailCC            NVARCHAR(500)     = NULL,
    @mailSubject       NVARCHAR(100)     = NULL,
    @mailBody          NVARCHAR(MAX)     = NULL,
    @mailBodyFormat    NVARCHAR(50)      = NULL,
    @mailAttachments   NVARCHAR(4000)    = NULL,
    @SendBodyFormat    VARCHAR(20)       = ''TEXT'',

    @profile_name      NVARCHAR(128)     = ''AlertMailProfile'',
    @RowsAffected      INT               = 0,
    @ErrorMessage      NVARCHAR(2048)    = NULL,
    @OriginalMailTo    NVARCHAR(500)     = NULL,
    @OriginalSubject   NVARCHAR(100)     = NULL,
    @ProblemFiles      NVARCHAR(MAX)     = NULL,

    @CurrentMailSequence INT             = NULL,
    @ErrorOccurred     BIT               = 0,
    @CompositeErrorMsg NVARCHAR(MAX)     = NULL,
    @ProcessedCount    INT               = 0,

    @ErrorSubject      NVARCHAR(200)     = NULL,
    @ErrorBody         NVARCHAR(MAX)     = NULL,
    @TeamRecipients    NVARCHAR(500)     = NULL,

    @FileList          VARCHAR(4000)     = NULL,
    @Pos               INT               = NULL,
    @NextPos           INT               = NULL,
    @Item              NVARCHAR(4000)    = NULL,
    @FileName          VARCHAR(4000)     = NULL,
    @Cmd               VARCHAR(8000)     = NULL,
    @Result            VARCHAR(4000)     = NULL,
    @FileSize          BIGINT            = NULL,
    @ShortName         VARCHAR(4000)     = NULL,
    @FileExistsFlag    INT               = NULL,
    @CleanupDir        VARCHAR(4000)     = NULL,
    @FirstAttach       VARCHAR(4000)     = NULL;

DECLARE @Files TABLE (FileName VARCHAR(4000));

WHILE @ProcessedCount < @MaxPerRun
BEGIN
    SET @mail_sequence       = NULL;
    SET @mailFrom            = NULL;
    SET @mailTo              = NULL;
    SET @mailCC              = NULL;
    SET @mailSubject         = NULL;
    SET @mailBody            = NULL;
    SET @mailBodyFormat      = NULL;
    SET @mailAttachments     = NULL;
    SET @SendBodyFormat      = ''TEXT'';
    SET @OriginalMailTo      = NULL;
    SET @OriginalSubject     = NULL;
    SET @ProblemFiles        = NULL;
    SET @CurrentMailSequence = NULL;
    SET @ErrorOccurred       = 0;
    SET @CompositeErrorMsg   = '''';
    SET @RowsAffected        = 0;
    SET @ErrorMessage        = NULL;
    SET @ErrorSubject        = NULL;
    SET @ErrorBody           = NULL;
    SET @CleanupDir         = NULL;
    SET @FirstAttach         = NULL;
    DELETE FROM @Files;

    BEGIN TRY
        SELECT TOP (1)
            @mail_sequence     = mail_sequence,
            @mailFrom          = mailFrom,
            @mailTo            = mailTo,
            @mailCC            = mailCC,
            @mailSubject       = mailSubject,
            @mailBody          = mailBody,
            @mailBodyFormat    = mailBodyFormat,
            @mailAttachments   = mailAttachments,
            @OriginalMailTo    = mailTo,
            @OriginalSubject   = mailSubject
        FROM [adm].[t_EmailQueue_local]
        WHERE sentYN = ''N''
        ORDER BY mail_sequence ASC;

        SET @RowsAffected = @@ROWCOUNT;
    END TRY
    BEGIN CATCH
        SET @ErrorMessage = ''Error selecting email from local queue: '' + ERROR_MESSAGE();
        PRINT @ErrorMessage;
        RAISERROR(@ErrorMessage, 16, 1);
        BREAK;
    END CATCH;

    IF @RowsAffected = 0
        BREAK;

    SET @CurrentMailSequence = @mail_sequence;
    SET @SendBodyFormat = @mailBodyFormat;
    IF @SendBodyFormat IS NULL OR @SendBodyFormat = ''''
        SET @SendBodyFormat = ''TEXT'';

    IF @mailFrom = ''mics.fcsa.ca''
        SET @mailFrom = ''mics@fcsa.ca'';

    IF @mailTo IS NOT NULL
        SET @mailTo = REPLACE(@mailTo, '','', '';'');
    IF @mailCC IS NOT NULL
        SET @mailCC = REPLACE(@mailCC, '','', '';'');

    PRINT ''Processing local mail_sequence '' + CAST(@CurrentMailSequence AS VARCHAR(20));

    BEGIN TRY
        UPDATE [adm].[t_EmailQueue_local]
        SET mailAttachments = REPLACE(mailAttachments, ''\\EC2AMAZ-9DKDM82\REMICS-D:'', ''D:'')
        WHERE mailAttachments LIKE ''%EC2AMAZ-9DKDM82%''
          AND mail_sequence = @CurrentMailSequence;

        SELECT @mailAttachments = mailAttachments
        FROM [adm].[t_EmailQueue_local]
        WHERE mail_sequence = @CurrentMailSequence;

        IF @mailAttachments IS NOT NULL AND @mailAttachments <> ''''
        BEGIN
            IF (@mailAttachments LIKE ''%EC2AMAZ-2013EDB%'' OR @mailAttachments LIKE ''%10.0.0.67%'')
               AND @mailAttachments NOT LIKE ''%\MicsEmailStaging\%''
               AND @mailAttachments NOT LIKE ''%\Inetpub\remicsdev\%''
            BEGIN
                SET @ErrorOccurred = 1;
                SET @CompositeErrorMsg = @CompositeErrorMsg + ''Foreign prod path in local queue — use adm.t_EmailQueue for legacy prod IIS; '';
            END
        END
    END TRY
    BEGIN CATCH
        SET @ErrorOccurred = 1;
        SET @CompositeErrorMsg = @CompositeErrorMsg + ''Error fixing file paths: '' + ERROR_MESSAGE() + ''; '';
    END CATCH;

    IF @ErrorOccurred = 0 AND @mailAttachments IS NOT NULL AND @mailAttachments <> ''''
    BEGIN
        SET @FileList = REPLACE(REPLACE(@mailAttachments, CHAR(13), ''''), CHAR(10), '''');

        IF @FileList <> ''''
        BEGIN
            SET @Pos = 1;
            SET @FileList = @FileList + '';'';

            WHILE @Pos <= LEN(@FileList)
            BEGIN
                SET @NextPos = CHARINDEX('';'', @FileList, @Pos);
                IF @NextPos = 0
                    SET @NextPos = LEN(@FileList) + 1;

                SET @Item = LTRIM(RTRIM(SUBSTRING(@FileList, @Pos, @NextPos - @Pos)));

                IF @Item <> ''''
                    INSERT INTO @Files (FileName) VALUES (@Item);

                SET @Pos = @NextPos + 1;
            END;

            IF OBJECT_ID(''tempdb..#Results'') IS NOT NULL
                DROP TABLE #Results;

            CREATE TABLE #Results (
                FileName      VARCHAR(4000),
                ExistsFlag    BIT,
                FileSizeBytes BIGINT NULL,
                Status        VARCHAR(100)
            );

            WHILE EXISTS (SELECT 1 FROM @Files)
            BEGIN
                SELECT TOP 1 @FileName = FileName FROM @Files ORDER BY FileName;
                DELETE FROM @Files WHERE FileName = @FileName;

                IF @ErrorOccurred = 1
                    BREAK;

                BEGIN TRY
                    IF OBJECT_ID(''tempdb..#Fx'') IS NOT NULL
                        DROP TABLE #Fx;

                    CREATE TABLE #Fx (
                        FileExists INT,
                        FileIsDirectory INT,
                        ParentDirectoryExists INT
                    );

                    INSERT INTO #Fx EXEC master.dbo.xp_fileexist @FileName;
                    SET @FileExistsFlag = NULL;
                    SELECT @FileExistsFlag = FileExists FROM #Fx;
                    DROP TABLE #Fx;

                    IF ISNULL(@FileExistsFlag, 0) <> 1
                    BEGIN
                        INSERT INTO #Results VALUES (@FileName, 0, NULL, ''FILE NOT FOUND'');
                        SET @ErrorOccurred = 1;
                        SET @CompositeErrorMsg = @CompositeErrorMsg + ''File not found: '' + @FileName + ''; '';
                    END
                    ELSE
                    BEGIN
                        INSERT INTO #Results VALUES (@FileName, 1, NULL, ''OK'');
                    END;
                END TRY
                BEGIN CATCH
                    SET @ErrorOccurred = 1;
                    SET @CompositeErrorMsg = @CompositeErrorMsg + ''Error checking file '' + ISNULL(@FileName, ''(null)'') + '': '' + ERROR_MESSAGE() + ''; '';
                END CATCH;
            END;

            SET @ProblemFiles = NULL;

            WHILE EXISTS (SELECT 1 FROM #Results WHERE Status IN (''ZERO BYTE FILE'', ''FILE NOT FOUND''))
            BEGIN
                SELECT TOP 1
                    @ShortName = CASE
                        WHEN CHARINDEX(''\'', FileName) > 0
                        THEN RIGHT(FileName, CHARINDEX(''\'', REVERSE(FileName)) - 1)
                        ELSE FileName
                    END,
                    @FileName = FileName
                FROM #Results
                WHERE Status IN (''ZERO BYTE FILE'', ''FILE NOT FOUND'')
                ORDER BY FileName;

                DELETE FROM #Results WHERE FileName = @FileName;

                IF @ProblemFiles IS NULL
                    SET @ProblemFiles = @ShortName;
                ELSE
                    SET @ProblemFiles = @ProblemFiles + '';'' + @ShortName;
            END;

            DROP TABLE #Results;
        END
    END;

    IF @ErrorOccurred = 1
    BEGIN
        SET @TeamRecipients = ''jscott@fcsa.ca;sbekhsat@fcsa.ca;plin@fcsa.ca;alejandro.moreno@sympatico.ca;ablesonb@venn.ca'';

        IF @OriginalSubject LIKE ''%TSIP%''
        BEGIN
            SET @ErrorSubject = ''TSIP Error - '' + @OriginalSubject;
            SET @ErrorBody =
                ''TSIP processing error occurred. Original subject: '' + @OriginalSubject +
                ''. Errors: '' + @CompositeErrorMsg +
                ''. Problem files: '' + ISNULL(@ProblemFiles, '''') +
                ''. Please check the TSIP integration.'';
        END
        ELSE
        BEGIN
            SET @ErrorSubject = ''Email Processing Error - '' + @OriginalSubject;
            SET @ErrorBody =
                ''Error processing local queue email (Sequence '' + CAST(@CurrentMailSequence AS VARCHAR(20)) + ''):'' + CHAR(13) + CHAR(10) +
                ''Errors: '' + @CompositeErrorMsg + CHAR(13) + CHAR(10) +
                ''Original recipients: '' + ISNULL(@OriginalMailTo, '''') + CHAR(13) + CHAR(10) +
                ''Original subject: '' + ISNULL(@OriginalSubject, '''');
        END;

        BEGIN TRY
            EXEC msdb.dbo.sp_send_dbmail
                @profile_name    = @profile_name,
                @from_address    = @mailFrom,
                @recipients      = @TeamRecipients,
                @copy_recipients = NULL,
                @subject         = @ErrorSubject,
                @body            = @ErrorBody,
                @body_format     = @SendBodyFormat;
        END TRY
        BEGIN CATCH
            PRINT ''Failed to send error notification: '' + ERROR_MESSAGE();
        END CATCH;

        UPDATE [adm].[t_EmailQueue_local]
        SET
            sentYN       = ''E'',
            ErrorMsg     = @CompositeErrorMsg,
            mailTo       = @TeamRecipients,
            mailCC       = NULL,
            mailSubject  = @ErrorSubject,
            mailBody     = @ErrorBody,
            AttemptCount = ISNULL(AttemptCount, 0) + 1,
            LastAttempt  = GETDATE()
        WHERE mail_sequence = @CurrentMailSequence;

        PRINT ''Skipped (E). Local sequence: '' + CAST(@CurrentMailSequence AS VARCHAR(20));
    END
    ELSE
    BEGIN
        BEGIN TRY
            IF @mailAttachments IS NULL OR LTRIM(RTRIM(@mailAttachments)) = ''''
            BEGIN
                EXEC msdb.dbo.sp_send_dbmail
                    @profile_name     = @profile_name,
                    @from_address     = @mailFrom,
                    @recipients       = @mailTo,
                    @copy_recipients  = @mailCC,
                    @subject          = @mailSubject,
                    @body             = @mailBody,
                    @body_format      = @SendBodyFormat;
            END
            ELSE
            BEGIN
                EXEC msdb.dbo.sp_send_dbmail
                    @profile_name     = @profile_name,
                    @from_address     = @mailFrom,
                    @recipients       = @mailTo,
                    @copy_recipients  = @mailCC,
                    @subject          = @mailSubject,
                    @body             = @mailBody,
                    @body_format      = @SendBodyFormat,
                    @file_attachments = @mailAttachments;
            END

            UPDATE [adm].[t_EmailQueue_local]
            SET
                sentYN   = ''Y'',
                SentDate = GETDATE(),
                ErrorMsg = NULL
            WHERE mail_sequence = @mail_sequence;

            -- Staging cleanup (\\IIS-REMICS-PROD\MicsEmailStaging\{batch}\...)
            IF @mailAttachments IS NOT NULL AND @mailAttachments LIKE ''%\MicsEmailStaging\%''
            BEGIN
                SET @FirstAttach = LTRIM(RTRIM(
                    CASE WHEN CHARINDEX('';'', @mailAttachments) > 0
                         THEN LEFT(@mailAttachments, CHARINDEX('';'', @mailAttachments) - 1)
                         ELSE @mailAttachments END));
                IF CHARINDEX(''\'', @FirstAttach) > 0
                    SET @CleanupDir = LEFT(@FirstAttach, LEN(@FirstAttach) - CHARINDEX(''\'', REVERSE(@FirstAttach)));
                IF @CleanupDir IS NOT NULL AND @CleanupDir LIKE ''%\MicsEmailStaging\%''
                BEGIN
                    SET @Cmd = ''powershell -NoProfile -command "Remove-Item -LiteralPath '''''' + REPLACE(@CleanupDir, '''''''', '''''''''''') + '''''' -Recurse -Force -ErrorAction SilentlyContinue"'';
                    EXEC xp_cmdshell @Cmd, NO_OUTPUT;
                END
            END

            PRINT ''Sent (Y). Local sequence: '' + CAST(@mail_sequence AS VARCHAR(20));
        END TRY
        BEGIN CATCH
            SET @ErrorMessage =
                ''Email send FAILED (Local sequence '' + CAST(@mail_sequence AS VARCHAR(20)) + ''): Msg '' +
                CAST(ERROR_NUMBER() AS VARCHAR(20)) + '', Line '' + CAST(ERROR_LINE() AS VARCHAR(20)) + '': '' + ERROR_MESSAGE();

            UPDATE [adm].[t_EmailQueue_local]
            SET
                sentYN       = ''E'',
                ErrorMsg     = ISNULL(ErrorMsg + ''; '', '''') + @ErrorMessage,
                AttemptCount = ISNULL(AttemptCount, 0) + 1,
                LastAttempt  = GETDATE()
            WHERE mail_sequence = @mail_sequence;

            PRINT @ErrorMessage;
        END CATCH;
    END;

    SET @ProcessedCount = @ProcessedCount + 1;
END;

PRINT ''Email Queue Local job finished. Processed '' + CAST(@ProcessedCount AS VARCHAR(20)) + '' row(s).'';

SELECT TOP 5 mail_sequence, sentYN, mailSubject, mailTo, ErrorMsg
FROM [adm].[t_EmailQueue_local]
WHERE sentYN = ''N''
ORDER BY mail_sequence ASC;';
IF @@SERVERNAME <> @ProdServer
BEGIN
    RAISERROR('Run this on %s. This session is %s.', 16, 1, @ProdServer, @@SERVERNAME);
    RETURN;
END

IF DB_ID(@DbName) IS NULL
BEGIN
    RAISERROR('Database %s is not on this instance.', 16, 1, @DbName);
    RETURN;
END

IF OBJECT_ID(N'ReMicsDev.adm.t_EmailQueue_local', N'U') IS NULL
BEGIN
    RAISERROR('ReMicsDev.adm.t_EmailQueue_local is missing. Apply the overlay before this job.', 16, 1);
    RETURN;
END

SET @profileExists = CASE
    WHEN EXISTS (SELECT 1 FROM msdb.dbo.sysmail_profile WHERE name = @ProfileName) THEN 1
    ELSE 0
END;

SELECT @jobId = job_id
FROM msdb.dbo.sysjobs
WHERE name = @JobName;

IF @jobId IS NULL
BEGIN
    EXEC msdb.dbo.sp_add_job
        @job_name = @JobName,
        @enabled = @EnableJob,
        @description = N'ReMicsDev: send adm.t_EmailQueue_local through AlertMailProfile. Created disabled.',
        @job_id = @jobId OUTPUT;

    EXEC msdb.dbo.sp_add_jobstep
        @job_id = @jobId,
        @step_name = N'Mail local queue',
        @subsystem = N'TSQL',
        @database_name = @DbName,
        @command = @cmd,
        @on_success_action = 1,
        @on_fail_action = 2;

    EXEC msdb.dbo.sp_add_jobschedule
        @job_id = @jobId,
        @name = @ScheduleName,
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_subday_type = 4,
        @freq_subday_interval = 2,
        @active_start_time = 0;

    EXEC msdb.dbo.sp_add_jobserver
        @job_id = @jobId,
        @server_name = N'(LOCAL)';
END
ELSE
BEGIN
    EXEC msdb.dbo.sp_update_job
        @job_id = @jobId,
        @enabled = @EnableJob,
        @description = N'ReMicsDev: send adm.t_EmailQueue_local through AlertMailProfile.';

    IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobsteps WHERE job_id = @jobId AND step_id = 1)
        EXEC msdb.dbo.sp_update_jobstep
            @job_id = @jobId,
            @step_id = 1,
            @step_name = N'Mail local queue',
            @subsystem = N'TSQL',
            @database_name = @DbName,
            @command = @cmd,
            @on_success_action = 1,
            @on_fail_action = 2;
    ELSE
        EXEC msdb.dbo.sp_add_jobstep
            @job_id = @jobId,
            @step_name = N'Mail local queue',
            @subsystem = N'TSQL',
            @database_name = @DbName,
            @command = @cmd,
            @on_success_action = 1,
            @on_fail_action = 2;

    IF NOT EXISTS (
        SELECT 1
        FROM msdb.dbo.sysjobschedules AS js
        JOIN msdb.dbo.sysschedules AS s ON s.schedule_id = js.schedule_id
        WHERE js.job_id = @jobId AND s.name = @ScheduleName
    )
        EXEC msdb.dbo.sp_add_jobschedule
            @job_id = @jobId,
            @name = @ScheduleName,
            @enabled = 1,
            @freq_type = 4,
            @freq_interval = 1,
            @freq_subday_type = 4,
            @freq_subday_interval = 2,
            @active_start_time = 0;

    IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysjobservers WHERE job_id = @jobId)
        EXEC msdb.dbo.sp_add_jobserver
            @job_id = @jobId,
            @server_name = N'(LOCAL)';
END

SELECT
    j.name AS job_name,
    j.enabled,
    s.database_name,
    s.step_name,
    @profileExists AS alert_mail_profile_exists
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobsteps AS s ON s.job_id = j.job_id
WHERE j.job_id = @jobId;

SELECT
    mail_sequence,
    mailTo,
    mailSubject,
    sentYN,
    mailAttachments
FROM ReMicsDev.adm.t_EmailQueue_local
WHERE sentYN = 'N'
ORDER BY mail_sequence;

IF @InsertTestRow = 1
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM ReMicsDev.adm.t_EmailQueue_local
        WHERE sentYN = 'N'
          AND mailTo = @TestTo
          AND mailSubject = @TestSubject
    )
        INSERT INTO ReMicsDev.adm.t_EmailQueue_local
            (mailFrom, mailTo, mailSubject, mailBody, mailBodyFormat)
        VALUES
            (N'mics@fcsa.ca', @TestTo, @TestSubject,
             N'This row is the production test of ReMics Email Queue. No attachment.', N'TEXT');

    SELECT
        mail_sequence,
        mailFrom,
        mailTo,
        mailSubject,
        sentYN,
        mailAttachments
    FROM ReMicsDev.adm.t_EmailQueue_local
    WHERE mailSubject = @TestSubject
    ORDER BY mail_sequence DESC;
END

IF @StartJob = 1
BEGIN
    IF @profileExists = 0
    BEGIN
        RAISERROR('AlertMailProfile is not on this instance. The job is left disabled and was not started.', 16, 1);
        RETURN;
    END

    IF EXISTS (
        SELECT 1
        FROM ReMicsDev.adm.t_EmailQueue_local
        WHERE sentYN = 'N'
          AND (
                mailTo <> @TestTo
             OR mailSubject <> @TestSubject
             OR mailAttachments IS NOT NULL
          )
    )
    BEGIN
        RAISERROR('An unsent row is not the jscott test message. The job was not started.', 16, 1);
        RETURN;
    END

    IF NOT EXISTS (
        SELECT 1
        FROM ReMicsDev.adm.t_EmailQueue_local
        WHERE sentYN = 'N'
          AND mailTo = @TestTo
          AND mailSubject = @TestSubject
          AND mailAttachments IS NULL
    )
    BEGIN
        RAISERROR('No unsent test row. Set @InsertTestRow = 1 and run again before @StartJob.', 16, 1);
        RETURN;
    END

    EXEC msdb.dbo.sp_start_job @job_name = @JobName;
END