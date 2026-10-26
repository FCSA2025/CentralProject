-- acctw.NightlyFeesDb
-- Copy classic fee + DB storage snapshots into acctw for one as_of_date.
-- Safe to run beside acctw.NightlySnapshots:
--   * does not DROP/alter NightlySnapshots
--   * does not touch disk_*, usage_daily, facts, or harvest_state
--   * never DELETE/UPDATE acctw rows (insert missing keys only)
--   * if classic source has 0 rows, this is a no-op
-- Fee sources (first that has rows for @as_of_date):
--   alltot:    dbo.t_feecalalltot, else foad.feecalalltot
--   xreplace:  dbo.t_feecalxreplace, else foad.feecalxreplace
-- SQL Server 2014: DROP + CREATE. Apply: sqlcmd -I -d micsprod
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'acctw.NightlyFeesDb', N'P') IS NOT NULL
    DROP PROCEDURE acctw.NightlyFeesDb;
GO

CREATE PROCEDURE acctw.NightlyFeesDb
    @as_of_date date = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ANSI_NULL_DFLT_ON ON;

    IF @as_of_date IS NULL
        SET @as_of_date = DATEADD(day, -1, CAST(GETDATE() AS date));

    DECLARE @started datetime = GETDATE();
    DECLARE @rows int = 0;
    DECLARE @n_alltot int = 0;
    DECLARE @n_xrep int = 0;
    DECLARE @n_db int = 0;
    DECLARE @src_alltot varchar(40) = N'(none)';
    DECLARE @src_xrep varchar(40) = N'(none)';
    DECLARE @err varchar(1000);
    DECLARE @job_id bigint;

    CREATE TABLE #alltot (
        date        date        NOT NULL,
        operator    varchar(6)  COLLATE DATABASE_DEFAULT NOT NULL,
        admin_name  varchar(40) COLLATE DATABASE_DEFAULT NULL,
        ts_fee      float       NOT NULL,
        es_fee      float       NOT NULL
    );
    CREATE TABLE #xrep (
        date        date        NOT NULL,
        operator    varchar(6)  COLLATE DATABASE_DEFAULT NOT NULL,
        admin_name  varchar(40) COLLATE DATABASE_DEFAULT NULL,
        tx_fee      float       NOT NULL,
        rx_fee      float       NOT NULL
    );

    BEGIN TRY
        INSERT INTO acctw.job_run (job_name, as_of_date, status, started_at)
        VALUES (N'nightly_fees_db', @as_of_date, N'ok', @started);
        SET @job_id = SCOPE_IDENTITY();

        /* ---- alltot: dbo.t_feecalalltot, else foad.feecalalltot ---- */
        IF OBJECT_ID(N'dbo.t_feecalalltot', N'U') IS NOT NULL
        BEGIN
            INSERT INTO #alltot (date, operator, admin_name, ts_fee, es_fee)
            SELECT
                date,
                RTRIM(oper) COLLATE DATABASE_DEFAULT,
                NULLIF(RTRIM(ISNULL(admin, '') COLLATE DATABASE_DEFAULT), ''),
                CAST(ISNULL(tstot, 0) AS float),
                CAST(ISNULL(estot, 0) AS float)
            FROM dbo.t_feecalalltot
            WHERE date = @as_of_date
              AND oper IS NOT NULL
              AND RTRIM(oper) COLLATE DATABASE_DEFAULT <> '';
            IF @@ROWCOUNT > 0 SET @src_alltot = N'dbo.t_feecalalltot';
        END

        IF NOT EXISTS (SELECT 1 FROM #alltot)
           AND OBJECT_ID(N'foad.feecalalltot', N'U') IS NOT NULL
        BEGIN
            INSERT INTO #alltot (date, operator, admin_name, ts_fee, es_fee)
            SELECT
                date,
                RTRIM(oper) COLLATE DATABASE_DEFAULT,
                NULLIF(RTRIM(ISNULL(admin, '') COLLATE DATABASE_DEFAULT), ''),
                CAST(ISNULL(tstot, 0) AS float),
                CAST(ISNULL(estot, 0) AS float)
            FROM foad.feecalalltot
            WHERE date = @as_of_date
              AND oper IS NOT NULL
              AND RTRIM(oper) COLLATE DATABASE_DEFAULT <> '';
            IF @@ROWCOUNT > 0 SET @src_alltot = N'foad.feecalalltot';
        END

        INSERT INTO acctw.fee_alltot_daily (as_of_date, operator, admin_name, ts_fee, es_fee)
        SELECT src.date, src.operator, src.admin_name, src.ts_fee, src.es_fee
        FROM #alltot src
        WHERE NOT EXISTS (
            SELECT 1
            FROM acctw.fee_alltot_daily d
            WHERE d.as_of_date = src.date
              AND d.operator = src.operator COLLATE DATABASE_DEFAULT
        );
        SET @n_alltot = @@ROWCOUNT;
        SET @rows += @n_alltot;

        /* ---- xreplace: dbo.t_feecalxreplace, else foad.feecalxreplace ---- */
        IF OBJECT_ID(N'dbo.t_feecalxreplace', N'U') IS NOT NULL
        BEGIN
            INSERT INTO #xrep (date, operator, admin_name, tx_fee, rx_fee)
            SELECT
                date,
                RTRIM(oper) COLLATE DATABASE_DEFAULT,
                NULLIF(RTRIM(ISNULL(admin, '') COLLATE DATABASE_DEFAULT), ''),
                CAST(ISNULL(txfee, 0) AS float),
                CAST(ISNULL(rxfee, 0) AS float)
            FROM dbo.t_feecalxreplace
            WHERE date = @as_of_date
              AND oper IS NOT NULL
              AND RTRIM(oper) COLLATE DATABASE_DEFAULT <> '';
            IF @@ROWCOUNT > 0 SET @src_xrep = N'dbo.t_feecalxreplace';
        END

        IF NOT EXISTS (SELECT 1 FROM #xrep)
           AND OBJECT_ID(N'foad.feecalxreplace', N'U') IS NOT NULL
        BEGIN
            INSERT INTO #xrep (date, operator, admin_name, tx_fee, rx_fee)
            SELECT
                date,
                RTRIM(oper) COLLATE DATABASE_DEFAULT,
                NULLIF(RTRIM(ISNULL(admin, '') COLLATE DATABASE_DEFAULT), ''),
                CAST(ISNULL(txfee, 0) AS float),
                CAST(ISNULL(rxfee, 0) AS float)
            FROM foad.feecalxreplace
            WHERE date = @as_of_date
              AND oper IS NOT NULL
              AND RTRIM(oper) COLLATE DATABASE_DEFAULT <> '';
            IF @@ROWCOUNT > 0 SET @src_xrep = N'foad.feecalxreplace';
        END

        INSERT INTO acctw.fee_xreplace_daily (as_of_date, operator, admin_name, tx_fee, rx_fee)
        SELECT src.date, src.operator, src.admin_name, src.tx_fee, src.rx_fee
        FROM #xrep src
        WHERE NOT EXISTS (
            SELECT 1
            FROM acctw.fee_xreplace_daily d
            WHERE d.as_of_date = src.date
              AND d.operator = src.operator COLLATE DATABASE_DEFAULT
        );
        SET @n_xrep = @@ROWCOUNT;
        SET @rows += @n_xrep;

        /* ---- db storage (operator rollup) ---- */
        INSERT INTO acctw.db_storage_daily (as_of_date, operator, mdb_bytes, opera_bytes)
        SELECT
            src.storage_date,
            src.operator,
            src.mdb_bytes,
            src.opera_bytes
        FROM (
            SELECT
                storage_date,
                RTRIM(operator) COLLATE DATABASE_DEFAULT AS operator,
                CAST(SUM(ISNULL(mdbstorage, 0)) AS bigint) AS mdb_bytes,
                CAST(SUM(ISNULL(operastorage, 0)) AS bigint) AS opera_bytes
            FROM acct.daily_storage
            WHERE storage_date = @as_of_date
              AND operator IS NOT NULL
              AND RTRIM(operator) COLLATE DATABASE_DEFAULT <> ''
            GROUP BY storage_date, RTRIM(operator) COLLATE DATABASE_DEFAULT
        ) src
        WHERE NOT EXISTS (
            SELECT 1
            FROM acctw.db_storage_daily d
            WHERE d.as_of_date = src.storage_date
              AND d.operator = src.operator COLLATE DATABASE_DEFAULT
        );
        SET @n_db = @@ROWCOUNT;
        SET @rows += @n_db;

        UPDATE acctw.job_run
        SET row_count = @rows, ended_at = GETDATE(), status = N'ok'
        WHERE job_run_id = @job_id;

        SELECT
            @as_of_date AS as_of_date,
            @src_alltot AS alltot_source,
            @n_alltot AS alltot_inserted,
            @src_xrep AS xreplace_source,
            @n_xrep AS xreplace_inserted,
            @n_db AS db_storage_inserted,
            @rows AS rows_inserted;
    END TRY
    BEGIN CATCH
        SET @err = LEFT(ERROR_MESSAGE(), 1000);
        IF @job_id IS NOT NULL
            UPDATE acctw.job_run
            SET status = N'fail', ended_at = GETDATE(), error_text = @err
            WHERE job_run_id = @job_id;
        ELSE
            INSERT INTO acctw.job_run (job_name, as_of_date, status, started_at, ended_at, error_text)
            VALUES (N'nightly_fees_db', @as_of_date, N'fail', @started, GETDATE(), @err);
        THROW;
    END CATCH
END
GO

PRINT 'acctw.NightlyFeesDb created';
GO
