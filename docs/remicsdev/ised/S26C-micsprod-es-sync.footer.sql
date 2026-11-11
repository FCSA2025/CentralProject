INSERT INTO #drop_loc (location)
SELECT location FROM main.me_site WHERE oprtyp = 'CE'
UNION
SELECT location FROM #site;

SELECT location, name, prov, oper, latit, strlatit, strlatits, longit, strlongit, strlongits,
       grnd, radio, rain, sdate, stats, nots, oprtyp, reg, mdate, mtime, userid
INTO #keep_site
FROM main.me_site
WHERE location NOT IN (SELECT location FROM #drop_loc);

SELECT *
INTO #keep_ante
FROM main.me_ante
WHERE location NOT IN (SELECT location FROM #drop_loc);

SELECT *
INTO #keep_azim
FROM main.me_azim
WHERE location NOT IN (SELECT location FROM #drop_loc);

SELECT *
INTO #keep_chan
FROM main.me_chan
WHERE location NOT IN (SELECT location FROM #drop_loc);

DELETE FROM main.me_chan WHERE location IN (SELECT location FROM #drop_loc);
DELETE FROM main.me_azim WHERE location IN (SELECT location FROM #drop_loc);
DELETE FROM main.me_ante WHERE location IN (SELECT location FROM #drop_loc);
DELETE FROM main.me_site WHERE location IN (SELECT location FROM #drop_loc);

INSERT INTO main.me_site (
    location, name, prov, oper, latit, strlatit, strlatits, longit, strlongit, strlongits,
    grnd, radio, rain, sdate, stats, nots, oprtyp, reg, mdate, mtime, userid
)
SELECT
    s.location,
    s.name,
    s.prov,
    s.oper,
    s.latit,
    RIGHT('00' + CAST(la.a / 360000 AS varchar(3)), 2) + '-'
        + RIGHT('00' + CAST((la.a / 6000) - ((la.a / 360000) * 60) AS varchar(2)), 2) + '-'
        + RIGHT('00' + CAST((la.a / 100) - ((((la.a / 360000) * 60) + ((la.a / 6000) - ((la.a / 360000) * 60))) * 60) AS varchar(2)), 2) + '.'
        + RIGHT('00' + CAST(la.a % 100 AS varchar(2)), 2),
    CASE WHEN s.latit > 0 THEN 'N' ELSE 'S' END,
    s.longit,
    RIGHT('000' + CAST(lo.a / 360000 AS varchar(3)), 3) + '-'
        + RIGHT('00' + CAST((lo.a / 6000) - ((lo.a / 360000) * 60) AS varchar(2)), 2) + '-'
        + RIGHT('00' + CAST((lo.a / 100) - ((((lo.a / 360000) * 60) + ((lo.a / 6000) - ((lo.a / 360000) * 60))) * 60) AS varchar(2)), 2) + '.'
        + RIGHT('00' + CAST(lo.a % 100 AS varchar(2)), 2),
    CASE WHEN s.longit < 0 THEN 'E' ELSE 'W' END,
    s.grnd, s.radio, s.rain, s.sdate, s.stats, s.nots, s.oprtyp, s.reg,
    @mdate, @mtime, NULL
FROM #site s
CROSS APPLY (SELECT CASE WHEN s.latit < 0 THEN -s.latit ELSE s.latit END AS a) la
CROSS APPLY (SELECT CASE WHEN s.longit < 0 THEN -s.longit ELSE s.longit END AS a) lo;

INSERT INTO main.me_ante (
    location, call1, txband, rxband, acodetx, acoderx, g_t, lnat, aht, afslt, afslr,
    txhgmax, rxhgmax, satlongit, satlong, satlongs, az, el, sarc1, sarc2, rxpre, txpre,
    rxtro, txtro, licence, satname, stata, nota, op2, antref, orbit, mdate, mtime, userid
)
SELECT
    location, call1, txband, rxband, acodetx, acoderx, g_t, lnat, aht, afslt, afslr,
    txhgmax, rxhgmax, satlongit, satlong, satlongs, az, el, sarc1, sarc2, rxpre, txpre,
    rxtro, txtro, licence, satname, stata, nota, op2, antref, orbit, @mdate, @mtime, NULL
FROM #ante;

INSERT INTO main.me_azim (location, call1, azim, elev, dist, loss, mdate, mtime, userid)
SELECT location, call1, azim, elev, dist, loss, @mdate, @mtime, NULL
FROM #azim;

INSERT INTO main.me_chan (
    location, call1, chid, freqtx, poltx, maxtxpower, pwrtx, p4khz, eqpttx, traftx, stattx, feetx,
    freqrx, polrx, pwrrx, eqptrx, trafrx, statrx, i20, it01, ip01, feerx, notc, srvctx, srvcrx,
    mdate, mtime, userid
)
SELECT
    location, call1, chid, freqtx, poltx, maxtxpower, pwrtx, p4khz, eqpttx, traftx, stattx, feetx,
    freqrx, polrx, pwrrx, eqptrx, trafrx, statrx, i20, it01, ip01, feerx, notc, srvctx, srvcrx,
    @mdate, @mtime, NULL
FROM #chan;

DECLARE @mismatch varchar(200);
SET @mismatch = NULL;

IF EXISTS (
    SELECT location, name, prov, oper, latit, longit, grnd, radio, rain, sdate, stats, nots, oprtyp, reg
    FROM #site
    EXCEPT
    SELECT location, CAST(name AS char(16)), prov, oper, latit, longit, grnd, radio, rain, sdate, stats, nots, oprtyp, reg
    FROM main.me_site
    WHERE location IN (SELECT location FROM #site)
)
    SET @mismatch = 'site rows differ from the PDF';

IF @mismatch IS NULL AND EXISTS (
    SELECT location FROM main.me_site WHERE oprtyp = 'CE'
    EXCEPT
    SELECT location FROM #site WHERE oprtyp = 'CE'
)
    SET @mismatch = 'a CE site remains that is not in the PDF';

IF @mismatch IS NULL AND EXISTS (
    SELECT * FROM #keep_site
    EXCEPT
    SELECT location, name, prov, oper, latit, strlatit, strlatits, longit, strlongit, strlongits,
           grnd, radio, rain, sdate, stats, nots, oprtyp, reg, mdate, mtime, userid
    FROM main.me_site
    WHERE location IN (SELECT location FROM #keep_site)
)
    SET @mismatch = 'a site outside the PDF was changed';

IF @mismatch IS NULL AND EXISTS (
    SELECT location, call1, txband, rxband, acodetx, acoderx, g_t, lnat, aht, afslt, afslr,
           txhgmax, rxhgmax, satlongit, satlong, satlongs, az, el, sarc1, sarc2, rxpre, txpre,
           rxtro, txtro, licence, satname, stata, nota, op2, antref, orbit
    FROM #ante
    EXCEPT
    SELECT location, call1, txband, rxband, acodetx, acoderx, g_t, lnat, aht, afslt, afslr,
           txhgmax, rxhgmax, satlongit, satlong, satlongs, az, el, sarc1, sarc2, rxpre, txpre,
           rxtro, txtro, licence, satname, stata, nota, op2, antref, orbit
    FROM main.me_ante
    WHERE location IN (SELECT location FROM #site)
)
    SET @mismatch = 'antenna rows differ from the PDF';

IF @mismatch IS NULL AND EXISTS (
    SELECT * FROM #keep_ante
    EXCEPT
    SELECT * FROM main.me_ante WHERE location IN (SELECT location FROM #keep_ante)
)
    SET @mismatch = 'an antenna outside the PDF was changed';

IF @mismatch IS NULL AND EXISTS (
    SELECT location, call1, azim, elev, dist, loss FROM #azim
    EXCEPT
    SELECT location, call1, azim, elev, dist, loss FROM main.me_azim
    WHERE location IN (SELECT location FROM #site)
)
    SET @mismatch = 'azimuth rows differ from the PDF';

IF @mismatch IS NULL AND EXISTS (
    SELECT * FROM #keep_azim
    EXCEPT
    SELECT * FROM main.me_azim WHERE location IN (SELECT location FROM #keep_azim)
)
    SET @mismatch = 'an azimuth outside the PDF was changed';

IF @mismatch IS NULL AND EXISTS (
    SELECT location, call1, chid, freqtx, poltx, maxtxpower, pwrtx, p4khz, eqpttx, traftx, stattx, feetx,
           freqrx, polrx, pwrrx, eqptrx, trafrx, statrx, i20, it01, ip01, feerx, notc, srvctx, srvcrx
    FROM #chan
    EXCEPT
    SELECT location, call1, chid, freqtx, poltx, maxtxpower, pwrtx, p4khz, eqpttx, traftx, stattx, feetx,
           freqrx, polrx, pwrrx, eqptrx, trafrx, statrx, i20, it01, ip01, feerx, notc, srvctx, srvcrx
    FROM main.me_chan
    WHERE location IN (SELECT location FROM #site)
)
    SET @mismatch = 'channel rows differ from the PDF';

IF @mismatch IS NULL AND EXISTS (
    SELECT * FROM #keep_chan
    EXCEPT
    SELECT * FROM main.me_chan WHERE location IN (SELECT location FROM #keep_chan)
)
    SET @mismatch = 'a channel outside the PDF was changed';

IF @mismatch IS NULL AND EXISTS (
    SELECT 1
    FROM main.me_site s
    JOIN #site p ON p.location = s.location
    CROSS APPLY (SELECT CASE WHEN p.latit < 0 THEN -p.latit ELSE p.latit END AS a) la
    CROSS APPLY (SELECT CASE WHEN p.longit < 0 THEN -p.longit ELSE p.longit END AS a) lo
    WHERE s.strlatits <> CASE WHEN p.latit > 0 THEN 'N' ELSE 'S' END
       OR s.strlongits <> CASE WHEN p.longit < 0 THEN 'E' ELSE 'W' END
       OR s.strlatit <>
            RIGHT('00' + CAST(la.a / 360000 AS varchar(3)), 2) + '-'
            + RIGHT('00' + CAST((la.a / 6000) - ((la.a / 360000) * 60) AS varchar(2)), 2) + '-'
            + RIGHT('00' + CAST((la.a / 100) - ((((la.a / 360000) * 60) + ((la.a / 6000) - ((la.a / 360000) * 60))) * 60) AS varchar(2)), 2) + '.'
            + RIGHT('00' + CAST(la.a % 100 AS varchar(2)), 2)
       OR s.strlongit <>
            RIGHT('000' + CAST(lo.a / 360000 AS varchar(3)), 3) + '-'
            + RIGHT('00' + CAST((lo.a / 6000) - ((lo.a / 360000) * 60) AS varchar(2)), 2) + '-'
            + RIGHT('00' + CAST((lo.a / 100) - ((((lo.a / 360000) * 60) + ((lo.a / 6000) - ((lo.a / 360000) * 60))) * 60) AS varchar(2)), 2) + '.'
            + RIGHT('00' + CAST(lo.a % 100 AS varchar(2)), 2)
)
    SET @mismatch = 'latitude or longitude text does not match the centisecond value';

IF @mismatch IS NULL AND DB_ID('ReMicsImport') IS NOT NULL
BEGIN
    IF EXISTS (
        SELECT location, name, prov, oper, latit, longit, grnd, radio, rain, sdate, stats, nots, oprtyp, reg
        FROM ReMicsImport.import.fe_isedespdfS26C_site
        EXCEPT
        SELECT location, CAST(name AS char(16)), prov, oper, latit, longit, grnd, radio, rain, sdate, stats, nots, oprtyp, reg
        FROM main.me_site
        WHERE location IN (SELECT location FROM #site)
    )
        SET @mismatch = 'sites do not match ReMicsImport.import.fe_isedespdfS26C_site';

    IF @mismatch IS NULL AND EXISTS (
        SELECT location, call1, txband, rxband, acodetx, acoderx, g_t, lnat, aht, afslt, afslr,
               txhgmax, rxhgmax, satlongit, satlong, satlongs, az, el, sarc1, sarc2, rxpre, txpre,
               rxtro, txtro, licence, satname, stata, nota, op2, antref, orbit
        FROM ReMicsImport.import.fe_isedespdfS26C_ante
        EXCEPT
        SELECT location, call1, txband, rxband, acodetx, acoderx, g_t, lnat, aht, afslt, afslr,
               txhgmax, rxhgmax, satlongit, satlong, satlongs, az, el, sarc1, sarc2, rxpre, txpre,
               rxtro, txtro, licence, satname, stata, nota, op2, antref, orbit
        FROM main.me_ante
        WHERE location IN (SELECT location FROM #site)
    )
        SET @mismatch = 'antennas do not match ReMicsImport.import.fe_isedespdfS26C_ante';

    IF @mismatch IS NULL AND EXISTS (
        SELECT location, call1, azim, elev, dist, loss
        FROM ReMicsImport.import.fe_isedespdfS26C_azim
        EXCEPT
        SELECT location, call1, azim, elev, dist, loss
        FROM main.me_azim
        WHERE location IN (SELECT location FROM #site)
    )
        SET @mismatch = 'azimuths do not match ReMicsImport.import.fe_isedespdfS26C_azim';

    IF @mismatch IS NULL AND EXISTS (
        SELECT location, call1, chid, freqtx, poltx, maxtxpower, pwrtx, p4khz, eqpttx, traftx, stattx, feetx,
               freqrx, polrx, pwrrx, eqptrx, trafrx, statrx, i20, it01, ip01, feerx, notc, srvctx, srvcrx
        FROM ReMicsImport.import.fe_isedespdfS26C_chan
        EXCEPT
        SELECT location, call1, chid, freqtx, poltx, maxtxpower, pwrtx, p4khz, eqpttx, traftx, stattx, feetx,
               freqrx, polrx, pwrrx, eqptrx, trafrx, statrx, i20, it01, ip01, feerx, notc, srvctx, srvcrx
        FROM main.me_chan
        WHERE location IN (SELECT location FROM #site)
    )
        SET @mismatch = 'channels do not match ReMicsImport.import.fe_isedespdfS26C_chan';
END

IF @mismatch IS NOT NULL
BEGIN
    ROLLBACK TRANSACTION;
    RAISERROR('S26C earth-station apply rolled back: %s', 16, 1, @mismatch);
    RETURN;
END

COMMIT TRANSACTION;

SELECT 'applied' AS result, @mdate AS mdate, @mtime AS mtime,
       (SELECT COUNT(*) FROM main.me_site) AS sites,
       (SELECT COUNT(*) FROM main.me_site WHERE oprtyp = 'CE') AS ce_sites,
       (SELECT COUNT(*) FROM main.me_site WHERE oprtyp = 'FE') AS fe_sites,
       (SELECT COUNT(*) FROM main.me_ante) AS antes,
       (SELECT COUNT(*) FROM main.me_azim) AS azims,
       (SELECT COUNT(*) FROM main.me_chan) AS chans;
