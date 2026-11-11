/*
    S26C earth stations: make micsprod.main match the import PDF.

    Source: ReMicsImport.import.fe_isedespdfS26C_site / _ante / _azim / _chan
            (429 sites, 978 antennas, 2934 azimuths, 3210 channels; every cmd is A).
    Target: micsprod.main.me_site / me_ante / me_azim / me_chan on SQL Server 2014.

    What it does, in one transaction:
      1. Removes every non-member earth station (oprtyp CE) and its antennas,
         azimuths, and channels. Two CE locations are not in this PDF.
      2. Replaces every location that is in the PDF, including the 82 locations
         that are currently member (FE) rows. Their site, antenna, azimuth, and
         channel rows become the PDF rows.
      3. Leaves every other location (FE and UE that are not in the PDF) unchanged.

    Latitude and longitude strings are the same conversion MeUpdate uses
    (centiseconds to dd-mm-ss.pp / ddd-mm-ss.pp, N/S and E/W).
    mdate and mtime are stamped at run time. userid is left null.
    The PDF name is 16 characters; main.me_site.name is 32.

    The script rolls back if the written rows do not match the PDF data in
    this file. On a server that also has ReMicsImport, it rolls back unless
    those rows also match the live PDF tables.

    Run in the micsprod database:
      sqlcmd -S <2014 instance> -d micsprod -E -b -i S26C-micsprod-es-sync.sql
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

IF DB_NAME() <> 'micsprod'
BEGIN
    RAISERROR('Run this script in the micsprod database.', 16, 1);
    RETURN;
END

BEGIN TRANSACTION;

DECLARE @mdate char(10);
DECLARE @mtime char(8);
SET @mdate = CONVERT(char(10), GETDATE(), 102);
SET @mtime = CONVERT(char(5), GETDATE(), 108);

CREATE TABLE #site (
    location char(10) COLLATE DATABASE_DEFAULT NOT NULL,
    name     char(16) COLLATE DATABASE_DEFAULT NULL,
    prov     char(2) COLLATE DATABASE_DEFAULT  NULL,
    oper     char(6) COLLATE DATABASE_DEFAULT  NULL,
    latit    int      NULL,
    longit   int      NULL,
    grnd     real     NULL,
    radio    char(2) COLLATE DATABASE_DEFAULT  NULL,
    rain     smallint NULL,
    sdate    char(10) COLLATE DATABASE_DEFAULT NULL,
    stats    char(1) COLLATE DATABASE_DEFAULT  NULL,
    nots     char(4) COLLATE DATABASE_DEFAULT  NULL,
    oprtyp   char(2) COLLATE DATABASE_DEFAULT  NULL,
    reg      char(2) COLLATE DATABASE_DEFAULT  NULL
);

CREATE TABLE #ante (
    location  char(10) COLLATE DATABASE_DEFAULT NOT NULL,
    call1     char(9) COLLATE DATABASE_DEFAULT  NOT NULL,
    txband    char(4) COLLATE DATABASE_DEFAULT  NULL,
    rxband    char(4) COLLATE DATABASE_DEFAULT  NULL,
    acodetx   char(12) COLLATE DATABASE_DEFAULT NULL,
    acoderx   char(12) COLLATE DATABASE_DEFAULT NULL,
    g_t       real     NULL,
    lnat      real     NULL,
    aht       real     NULL,
    afslt     real     NULL,
    afslr     real     NULL,
    txhgmax   real     NULL,
    rxhgmax   real     NULL,
    satlongit int      NULL,
    satlong   real     NULL,
    satlongs  char(1) COLLATE DATABASE_DEFAULT  NULL,
    az        real     NULL,
    el        real     NULL,
    sarc1     real     NULL,
    sarc2     real     NULL,
    rxpre     real     NULL,
    txpre     real     NULL,
    rxtro     real     NULL,
    txtro     real     NULL,
    licence   char(13) COLLATE DATABASE_DEFAULT NULL,
    satname   char(16) COLLATE DATABASE_DEFAULT NULL,
    stata     char(1) COLLATE DATABASE_DEFAULT  NULL,
    nota      char(4) COLLATE DATABASE_DEFAULT  NULL,
    op2       char(2) COLLATE DATABASE_DEFAULT  NULL,
    antref    int      NULL,
    orbit     char(2) COLLATE DATABASE_DEFAULT  NULL
);

CREATE TABLE #azim (
    location char(10) COLLATE DATABASE_DEFAULT NOT NULL,
    call1    char(9) COLLATE DATABASE_DEFAULT  NOT NULL,
    azim     real     NOT NULL,
    elev     real     NULL,
    dist     real     NULL,
    loss     real     NULL
);

CREATE TABLE #chan (
    location   char(10) COLLATE DATABASE_DEFAULT NOT NULL,
    call1      char(9) COLLATE DATABASE_DEFAULT  NOT NULL,
    chid       char(4) COLLATE DATABASE_DEFAULT  NOT NULL,
    freqtx     float    NULL,
    poltx      char(1) COLLATE DATABASE_DEFAULT  NULL,
    maxtxpower real     NULL,
    pwrtx      real     NULL,
    p4khz      real     NULL,
    eqpttx     char(8) COLLATE DATABASE_DEFAULT  NULL,
    traftx     char(6) COLLATE DATABASE_DEFAULT  NULL,
    stattx     char(1) COLLATE DATABASE_DEFAULT  NULL,
    feetx      char(2) COLLATE DATABASE_DEFAULT  NULL,
    freqrx     float    NULL,
    polrx      char(1) COLLATE DATABASE_DEFAULT  NULL,
    pwrrx      real     NULL,
    eqptrx     char(8) COLLATE DATABASE_DEFAULT  NULL,
    trafrx     char(6) COLLATE DATABASE_DEFAULT  NULL,
    statrx     char(1) COLLATE DATABASE_DEFAULT  NULL,
    i20        real     NULL,
    it01       real     NULL,
    ip01       real     NULL,
    feerx      char(2) COLLATE DATABASE_DEFAULT  NULL,
    notc       char(4) COLLATE DATABASE_DEFAULT  NULL,
    srvctx     char(6) COLLATE DATABASE_DEFAULT  NULL,
    srvcrx     char(6) COLLATE DATABASE_DEFAULT  NULL
);

CREATE TABLE #drop_loc (
    location char(10) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY
);
