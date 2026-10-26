-- acctw warehouse DDL (create once; no monthly tables)
-- Target database: micsprod
-- SQL Server 2014 compatible
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'acctw')
    EXEC(N'CREATE SCHEMA acctw AUTHORIZATION dbo');
GO

/* ---------- Layer A: facts ---------- */

IF OBJECT_ID(N'acctw.session_fact', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.session_fact (
        fact_id           bigint IDENTITY(1,1) NOT NULL,
        operator          varchar(6)  NOT NULL,
        micsid            varchar(8)  NOT NULL,
        session_end       datetime    NOT NULL,
        connect_seconds   int         NOT NULL CONSTRAINT DF_acctw_session_connect DEFAULT (0),
        project_code      varchar(10) NULL,
        source_info       varchar(80) NULL,
        harvested_at      datetime    NOT NULL CONSTRAINT DF_acctw_session_harvested DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_session_fact PRIMARY KEY CLUSTERED (fact_id)
    );
    CREATE UNIQUE NONCLUSTERED INDEX UX_acctw_session_fact_src
        ON acctw.session_fact (operator, micsid, session_end, connect_seconds, project_code);
    CREATE NONCLUSTERED INDEX IX_acctw_session_fact_end
        ON acctw.session_fact (session_end) INCLUDE (operator, connect_seconds);
END
GO

IF OBJECT_ID(N'acctw.job_cpu_fact', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.job_cpu_fact (
        fact_id           bigint IDENTITY(1,1) NOT NULL,
        operator          varchar(6)  NOT NULL,
        micsid            varchar(8)  NOT NULL,
        function_code     varchar(20) NOT NULL,
        ended_at          datetime    NOT NULL,
        wall_seconds      int         NOT NULL CONSTRAINT DF_acctw_job_wall DEFAULT (0),
        user_cpu_ms       int         NOT NULL CONSTRAINT DF_acctw_job_user DEFAULT (0),
        total_cpu_ms      int         NOT NULL CONSTRAINT DF_acctw_job_total DEFAULT (0),
        project_code      varchar(10) NULL,
        source_info       varchar(80) NULL,
        harvested_at      datetime    NOT NULL CONSTRAINT DF_acctw_job_harvested DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_job_cpu_fact PRIMARY KEY CLUSTERED (fact_id)
    );
    CREATE UNIQUE NONCLUSTERED INDEX UX_acctw_job_cpu_fact_src
        ON acctw.job_cpu_fact (operator, micsid, function_code, ended_at, wall_seconds, total_cpu_ms, project_code);
    CREATE NONCLUSTERED INDEX IX_acctw_job_cpu_fact_end
        ON acctw.job_cpu_fact (ended_at, function_code) INCLUDE (operator, total_cpu_ms);
END
GO

IF OBJECT_ID(N'acctw.disk_file_fact', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.disk_file_fact (
        fact_id           bigint IDENTITY(1,1) NOT NULL,
        as_of_date        date        NOT NULL,
        operator          varchar(6)  NOT NULL,
        micsid            varchar(8)  NOT NULL,
        rel_path          varchar(260) NOT NULL,
        bytes             bigint      NOT NULL,
        project_code      varchar(10) NULL,
        harvested_at      datetime    NOT NULL CONSTRAINT DF_acctw_disk_file_harvested DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_disk_file_fact PRIMARY KEY CLUSTERED (fact_id)
    );
    CREATE UNIQUE NONCLUSTERED INDEX UX_acctw_disk_file_fact
        ON acctw.disk_file_fact (as_of_date, operator, micsid, rel_path);
    CREATE NONCLUSTERED INDEX IX_acctw_disk_file_fact_date
        ON acctw.disk_file_fact (as_of_date, operator) INCLUDE (bytes);
END
GO

/* ---------- Layer B: daily snapshots ---------- */

IF OBJECT_ID(N'acctw.db_storage_daily', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.db_storage_daily (
        as_of_date        date        NOT NULL,
        operator          varchar(6)  NOT NULL,
        mdb_bytes         bigint      NOT NULL CONSTRAINT DF_acctw_db_mdb DEFAULT (0),
        opera_bytes       bigint      NOT NULL CONSTRAINT DF_acctw_db_opera DEFAULT (0),
        computed_at       datetime    NOT NULL CONSTRAINT DF_acctw_db_computed DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_db_storage_daily PRIMARY KEY CLUSTERED (as_of_date, operator)
    );
END
GO

IF OBJECT_ID(N'acctw.disk_storage_daily', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.disk_storage_daily (
        as_of_date        date        NOT NULL,
        operator          varchar(6)  NOT NULL,
        disk_bytes        bigint      NOT NULL CONSTRAINT DF_acctw_disk_bytes DEFAULT (0),
        file_count        int         NOT NULL CONSTRAINT DF_acctw_disk_files DEFAULT (0),
        computed_at       datetime    NOT NULL CONSTRAINT DF_acctw_disk_computed DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_disk_storage_daily PRIMARY KEY CLUSTERED (as_of_date, operator)
    );
END
GO

IF OBJECT_ID(N'acctw.fee_alltot_daily', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.fee_alltot_daily (
        as_of_date        date        NOT NULL,
        operator          varchar(6)  NOT NULL,
        admin_name        varchar(40) NULL,
        ts_fee            float       NOT NULL CONSTRAINT DF_acctw_alltot_ts DEFAULT (0),
        es_fee            float       NOT NULL CONSTRAINT DF_acctw_alltot_es DEFAULT (0),
        total_fee         AS (ts_fee + es_fee) PERSISTED,
        computed_at       datetime    NOT NULL CONSTRAINT DF_acctw_alltot_computed DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_fee_alltot_daily PRIMARY KEY CLUSTERED (as_of_date, operator)
    );
END
GO

IF OBJECT_ID(N'acctw.fee_xreplace_daily', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.fee_xreplace_daily (
        as_of_date        date        NOT NULL,
        operator          varchar(6)  NOT NULL,
        admin_name        varchar(40) NULL,
        tx_fee            float       NOT NULL CONSTRAINT DF_acctw_xrep_tx DEFAULT (0),
        rx_fee            float       NOT NULL CONSTRAINT DF_acctw_xrep_rx DEFAULT (0),
        total_fee         AS (tx_fee + rx_fee) PERSISTED,
        computed_at       datetime    NOT NULL CONSTRAINT DF_acctw_xrep_computed DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_fee_xreplace_daily PRIMARY KEY CLUSTERED (as_of_date, operator)
    );
END
GO

/* ---------- Layer C: daily flows ---------- */

IF OBJECT_ID(N'acctw.usage_daily', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.usage_daily (
        as_of_date        date        NOT NULL,
        operator          varchar(6)  NOT NULL,
        function_code     varchar(20) NOT NULL,
        event_count       int         NOT NULL CONSTRAINT DF_acctw_usage_cnt DEFAULT (0),
        connect_seconds   bigint      NOT NULL CONSTRAINT DF_acctw_usage_conn DEFAULT (0),
        user_cpu_ms       bigint      NOT NULL CONSTRAINT DF_acctw_usage_user DEFAULT (0),
        total_cpu_ms      bigint      NOT NULL CONSTRAINT DF_acctw_usage_total DEFAULT (0),
        computed_at       datetime    NOT NULL CONSTRAINT DF_acctw_usage_computed DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_usage_daily PRIMARY KEY CLUSTERED (as_of_date, operator, function_code)
    );
END
GO

/* ---------- Layer D: monthly published metrics ---------- */

IF OBJECT_ID(N'acctw.metric_monthly', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.metric_monthly (
        billing_year      int         NOT NULL,
        billing_month     int         NOT NULL,
        operator          varchar(6)  NOT NULL,
        metric_code       varchar(40) NOT NULL,
        metric_value      float       NOT NULL,
        unit              varchar(20) NOT NULL,
        computed_at       datetime    NOT NULL CONSTRAINT DF_acctw_metric_computed DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_metric_monthly PRIMARY KEY CLUSTERED (billing_year, billing_month, operator, metric_code)
    );
END
GO

/* ---------- Layer E: job control + harvest watermark ---------- */

IF OBJECT_ID(N'acctw.job_run', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.job_run (
        job_run_id        bigint IDENTITY(1,1) NOT NULL,
        job_name          varchar(40) NOT NULL,
        as_of_date        date        NULL,
        status            varchar(10) NOT NULL, -- ok / fail / missing
        row_count         int         NULL,
        started_at        datetime    NOT NULL,
        ended_at          datetime    NULL,
        error_text        varchar(1000) NULL,
        CONSTRAINT PK_acctw_job_run PRIMARY KEY CLUSTERED (job_run_id)
    );
    CREATE NONCLUSTERED INDEX IX_acctw_job_run_lookup
        ON acctw.job_run (job_name, as_of_date, started_at DESC);
END
GO

IF OBJECT_ID(N'acctw.harvest_state', N'U') IS NULL
BEGIN
    CREATE TABLE acctw.harvest_state (
        state_key         varchar(40) NOT NULL,
        watermark_dt      datetime    NULL,
        last_row_count    int         NULL,
        updated_at        datetime    NOT NULL CONSTRAINT DF_acctw_harvest_updated DEFAULT (GETDATE()),
        CONSTRAINT PK_acctw_harvest_state PRIMARY KEY CLUSTERED (state_key)
    );
    INSERT INTO acctw.harvest_state (state_key, watermark_dt, last_row_count)
    VALUES (N'daily_usage', '1900-01-01', 0);
END
GO

PRINT 'acctw DDL complete';
GO
