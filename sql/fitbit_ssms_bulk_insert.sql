/* =============================================================================
   Fitbit Fitness Tracker — SQL Server Bulk Insert Script
   Target   : SQL Server 2019+ / SSMS 22
   Author   : Richard Joy 
   Created  : 2026-03-04

   HOW TO RUN
   ----------
   1. Find and replace the placeholder path in every BULK INSERT block:
         C:\Users\richa\FitbitData\
      with the actual Windows folder where your 6 CSV files live.
      Example:  C:\Users\YohnDoe\Downloads\FitbitData\

   2. Make sure SQL Server has READ access to that folder.
      (Run this once as SA if needed:  EXEC sp_configure 'show advanced options',1;
       RECONFIGURE; EXEC sp_configure 'Ad Hoc Distributed Queries',1; RECONFIGURE;)

   3. Run the entire script in SSMS using F5 (or Execute).

   STRATEGY
   --------
   Because BULK INSERT cannot skip columns or transform values,
   the script uses a two-phase approach for each table:

     Phase 1 - Staging tables  (stg_*)
       Mirror the CSV file exactly — every column, all as VARCHAR.
       BULK INSERT loads raw text from the CSV with zero transformation.

     Phase 2 - Final tables
       INSERT INTO final_table ... SELECT ... FROM stg_*
       This is where redundant columns are excluded, data types are cast,
       True/False strings are converted to BIT, and NULLs are handled.

   After all loads, the staging tables are dropped.

   DATA QUALITY NOTES (from profiling)
   ------------------------------------
   - daily_activity  : 4 rows with calories=0 and sedentaryminutes=1440
                       (full non-wear days — loaded, flagged in comments)
   - daily_activity  : 77 rows with totalsteps=0 (rest / non-wear)
   - weight_log.fat  : 97% NULL (65 of 67 rows) — column is NULLABLE
   - weight_log.logid: NOT a unique key across users — stored for
                       reference only, excluded from PRIMARY KEY
   - ismanualreport  : arrives as string "True"/"False" — converted to BIT

   COLUMNS DROPPED (redundant derived columns present in every CSV)
   ----------------------------------------------------------------
   activitydate_date / activitydate_hour   (daily_activity)
   activityhour_date / activityhour_hour   (hourly_calories, intensities, steps)
   sleepday_date     / sleepday_hour       (sleep_day)
   date_date         / date_hour           (weight_log)
============================================================================= */


/* =============================================================================
   0.  DATABASE SETUP
   Change 'FitbitDB' to your target database name if needed.
============================================================================= */
USE FitbitDB;
GO

/* Enable advanced options required for BULK INSERT from local paths */
EXEC sp_configure 'show advanced options', 1;
RECONFIGURE;
EXEC sp_configure 'Ad Hoc Distributed Queries', 1;
RECONFIGURE;
GO


/* =============================================================================
   1.  FINAL TABLES
   Created first so foreign key references resolve cleanly.
   Drop order is reversed to respect any future FK additions.
============================================================================= */

/* ── Drop final tables if re-running ─────────────────────────────────────── */
IF OBJECT_ID('dbo.weight_log',         'U') IS NOT NULL DROP TABLE dbo.weight_log;
IF OBJECT_ID('dbo.sleep_day',          'U') IS NOT NULL DROP TABLE dbo.sleep_day;
IF OBJECT_ID('dbo.hourly_steps',       'U') IS NOT NULL DROP TABLE dbo.hourly_steps;
IF OBJECT_ID('dbo.hourly_intensities', 'U') IS NOT NULL DROP TABLE dbo.hourly_intensities;
IF OBJECT_ID('dbo.hourly_calories',    'U') IS NOT NULL DROP TABLE dbo.hourly_calories;
IF OBJECT_ID('dbo.daily_activity',     'U') IS NOT NULL DROP TABLE dbo.daily_activity;
GO

/* ── daily_activity ──────────────────────────────────────────────────────── */
CREATE TABLE dbo.daily_activity (
    id                          BIGINT          NOT NULL,
    activitydate                DATETIME2(0)    NOT NULL,
    totalsteps                  INT             NOT NULL    DEFAULT 0,
    totaldistance               FLOAT           NOT NULL    DEFAULT 0.0,
    trackerdistance             FLOAT           NOT NULL    DEFAULT 0.0,
    loggedactivitiesdistance    FLOAT           NOT NULL    DEFAULT 0.0,
    veryactivedistance          FLOAT           NOT NULL    DEFAULT 0.0,
    moderatelyactivedistance    FLOAT           NOT NULL    DEFAULT 0.0,
    lightactivedistance         FLOAT           NOT NULL    DEFAULT 0.0,
    sedentaryactivedistance     FLOAT           NOT NULL    DEFAULT 0.0,
    veryactiveminutes           INT             NOT NULL    DEFAULT 0,
    fairlyactiveminutes         INT             NOT NULL    DEFAULT 0,
    lightlyactiveminutes        INT             NOT NULL    DEFAULT 0,
    sedentaryminutes            INT             NOT NULL    DEFAULT 0,
    calories                    INT             NOT NULL    DEFAULT 0,

    CONSTRAINT PK_daily_activity
        PRIMARY KEY CLUSTERED (id, activitydate),

    CONSTRAINT CK_da_steps_nn
        CHECK (totalsteps >= 0),
    CONSTRAINT CK_da_calories_nn
        CHECK (calories >= 0),
    CONSTRAINT CK_da_distances_nn
        CHECK (
            totaldistance            >= 0 AND
            trackerdistance          >= 0 AND
            loggedactivitiesdistance >= 0 AND
            veryactivedistance       >= 0 AND
            moderatelyactivedistance >= 0 AND
            lightactivedistance      >= 0 AND
            sedentaryactivedistance  >= 0
        ),
    CONSTRAINT CK_da_minutes_nn
        CHECK (
            veryactiveminutes    >= 0 AND
            fairlyactiveminutes  >= 0 AND
            lightlyactiveminutes >= 0 AND
            sedentaryminutes     >= 0
        ),
    CONSTRAINT CK_da_minutes_max
        CHECK (
            veryactiveminutes + fairlyactiveminutes +
            lightlyactiveminutes + sedentaryminutes <= 1440
        )
);
GO

/* ── hourly_calories ─────────────────────────────────────────────────────── */
CREATE TABLE dbo.hourly_calories (
    id              BIGINT          NOT NULL,
    activityhour    DATETIME2(0)    NOT NULL,
    calories        INT             NOT NULL    DEFAULT 0,

    CONSTRAINT PK_hourly_calories
        PRIMARY KEY CLUSTERED (id, activityhour),

    CONSTRAINT CK_hc_calories_nn
        CHECK (calories >= 0)
);
GO

/* ── hourly_intensities ──────────────────────────────────────────────────── */
CREATE TABLE dbo.hourly_intensities (
    id                  BIGINT          NOT NULL,
    activityhour        DATETIME2(0)    NOT NULL,
    totalintensity      INT             NOT NULL    DEFAULT 0,
    averageintensity    FLOAT           NOT NULL    DEFAULT 0.0,

    CONSTRAINT PK_hourly_intensities
        PRIMARY KEY CLUSTERED (id, activityhour),

    CONSTRAINT CK_hi_intensity_nn
        CHECK (totalintensity >= 0 AND averageintensity >= 0.0)
);
GO

/* ── hourly_steps ────────────────────────────────────────────────────────── */
CREATE TABLE dbo.hourly_steps (
    id              BIGINT          NOT NULL,
    activityhour    DATETIME2(0)    NOT NULL,
    steptotal       INT             NOT NULL    DEFAULT 0,

    CONSTRAINT PK_hourly_steps
        PRIMARY KEY CLUSTERED (id, activityhour),

    CONSTRAINT CK_hs_steps_nn
        CHECK (steptotal >= 0)
);
GO

/* ── sleep_day ───────────────────────────────────────────────────────────── */
CREATE TABLE dbo.sleep_day (
    id                      BIGINT          NOT NULL,
    sleepday                DATETIME2(0)    NOT NULL,
    totalsleeprecords       INT             NOT NULL    DEFAULT 1,
    totalminutesasleep      INT             NOT NULL    DEFAULT 0,
    totaltimeinbed          INT             NOT NULL    DEFAULT 0,

    CONSTRAINT PK_sleep_day
        PRIMARY KEY CLUSTERED (id, sleepday),

    CONSTRAINT CK_sd_records_pos
        CHECK (totalsleeprecords > 0),
    CONSTRAINT CK_sd_minutes_nn
        CHECK (totalminutesasleep >= 0 AND totaltimeinbed >= 0),
    CONSTRAINT CK_sd_bed_gte_asleep
        CHECK (totaltimeinbed >= totalminutesasleep)
);
GO

/* ── weight_log ──────────────────────────────────────────────────────────── */
/*   NOTE: logid is NOT the primary key.
     Multiple users share the same logid value (Unix midnight epoch collision).
     The composite (id, date) is the true unique key.
     logid is kept as a reference/audit column only.                          */
CREATE TABLE dbo.weight_log (
    id              BIGINT          NOT NULL,
    date            DATETIME2(0)    NOT NULL,
    weightkg        FLOAT           NOT NULL,
    weightpounds    FLOAT           NOT NULL,
    fat             FLOAT               NULL,   -- 97% NULL; intentionally nullable
    bmi             FLOAT           NOT NULL,
    ismanualreport  BIT             NOT NULL,   -- 1 = manual entry, 0 = auto-sync
    logid           BIGINT              NULL,   -- reference only, NOT a unique key

    CONSTRAINT PK_weight_log
        PRIMARY KEY CLUSTERED (id, date),

    CONSTRAINT CK_wl_weight_pos
        CHECK (weightkg > 0 AND weightpounds > 0),
    CONSTRAINT CK_wl_bmi_pos
        CHECK (bmi > 0),
    CONSTRAINT CK_wl_fat_range
        CHECK (fat IS NULL OR (fat > 0 AND fat < 100))
);
GO

PRINT '>> Final tables created successfully';
GO


/* =============================================================================
   2.  STAGING TABLES
   One staging table per CSV.
   ALL columns stored as VARCHAR(100) so BULK INSERT never fails on type
   mismatches, True/False strings, or empty cells.
============================================================================= */

IF OBJECT_ID('dbo.stg_weight_log',         'U') IS NOT NULL DROP TABLE dbo.stg_weight_log;
IF OBJECT_ID('dbo.stg_sleep_day',          'U') IS NOT NULL DROP TABLE dbo.stg_sleep_day;
IF OBJECT_ID('dbo.stg_hourly_steps',       'U') IS NOT NULL DROP TABLE dbo.stg_hourly_steps;
IF OBJECT_ID('dbo.stg_hourly_intensities', 'U') IS NOT NULL DROP TABLE dbo.stg_hourly_intensities;
IF OBJECT_ID('dbo.stg_hourly_calories',    'U') IS NOT NULL DROP TABLE dbo.stg_hourly_calories;
IF OBJECT_ID('dbo.stg_daily_activity',     'U') IS NOT NULL DROP TABLE dbo.stg_daily_activity;
GO

/* Column order matches the CSV header exactly */

CREATE TABLE dbo.stg_daily_activity (
    id                          VARCHAR(20),
    activitydate                VARCHAR(30),
    totalsteps                  VARCHAR(15),
    totaldistance               VARCHAR(30),
    trackerdistance             VARCHAR(30),
    loggedactivitiesdistance    VARCHAR(30),
    veryactivedistance          VARCHAR(30),
    moderatelyactivedistance    VARCHAR(30),
    lightactivedistance         VARCHAR(30),
    sedentaryactivedistance     VARCHAR(30),
    veryactiveminutes           VARCHAR(10),
    fairlyactiveminutes         VARCHAR(10),
    lightlyactiveminutes        VARCHAR(10),
    sedentaryminutes            VARCHAR(10),
    calories                    VARCHAR(10),
    activitydate_date           VARCHAR(20),    -- redundant, dropped in Phase 2
    activitydate_hour           VARCHAR(5)      -- redundant (always 0), dropped in Phase 2
);

CREATE TABLE dbo.stg_hourly_calories (
    id                  VARCHAR(20),
    activityhour        VARCHAR(30),
    calories            VARCHAR(10),
    activityhour_date   VARCHAR(20),    -- redundant, dropped in Phase 2
    activityhour_hour   VARCHAR(5)      -- redundant, dropped in Phase 2
);

CREATE TABLE dbo.stg_hourly_intensities (
    id                  VARCHAR(20),
    activityhour        VARCHAR(30),
    totalintensity      VARCHAR(10),
    averageintensity    VARCHAR(20),
    activityhour_date   VARCHAR(20),    -- redundant, dropped in Phase 2
    activityhour_hour   VARCHAR(5)      -- redundant, dropped in Phase 2
);

CREATE TABLE dbo.stg_hourly_steps (
    id                  VARCHAR(20),
    activityhour        VARCHAR(30),
    steptotal           VARCHAR(10),
    activityhour_date   VARCHAR(20),    -- redundant, dropped in Phase 2
    activityhour_hour   VARCHAR(5)      -- redundant, dropped in Phase 2
);

CREATE TABLE dbo.stg_sleep_day (
    id                      VARCHAR(20),
    sleepday                VARCHAR(30),
    totalsleeprecords       VARCHAR(5),
    totalminutesasleep      VARCHAR(10),
    totaltimeinbed          VARCHAR(10),
    sleepday_date           VARCHAR(20),    -- redundant, dropped in Phase 2
    sleepday_hour           VARCHAR(5)      -- redundant (always 0), dropped in Phase 2
);

CREATE TABLE dbo.stg_weight_log (
    id              VARCHAR(20),
    date            VARCHAR(30),
    weightkg        VARCHAR(30),
    weightpounds    VARCHAR(30),
    fat             VARCHAR(20),    -- NULL-heavy; staged as VARCHAR, converted via NULLIF
    bmi             VARCHAR(20),
    ismanualreport  VARCHAR(10),    -- arrives as "True" / "False" string
    logid           VARCHAR(20),
    date_date       VARCHAR(20),    -- redundant, dropped in Phase 2
    date_hour       VARCHAR(5)      -- redundant, dropped in Phase 2
);
GO

PRINT '>> Staging tables created successfully';
GO


/* =============================================================================
   3.  BULK INSERT INTO STAGING TABLES
   !! IMPORTANT !!
   Replace  C:\YourPath\FitbitData  in every FROM clause below
   with the actual folder path on YOUR machine or server.
   The path must be accessible by the SQL Server service account.
============================================================================= */

/* ── daily_activity ──────────────────────────────────────────────────────── */
BULK INSERT dbo.stg_daily_activity
FROM 'C:\Users\richa\FitbitData\C_dailyActivity_merged.csv'
WITH (
    FIRSTROW        = 2,            -- skip header row
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    MAXERRORS       = 10            -- abort if more than 10 rows fail
);
GO
PRINT '>> BULK INSERT: stg_daily_activity  (' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows)';

/* ── hourly_calories ─────────────────────────────────────────────────────── */
BULK INSERT dbo.stg_hourly_calories
FROM 'C:\Users\richa\FitbitData\C_hourlyCalories_merged.csv'
WITH (
    FIRSTROW        = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    MAXERRORS       = 10
);
GO
PRINT '>> BULK INSERT: stg_hourly_calories  (' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows)';

/* ── hourly_intensities ──────────────────────────────────────────────────── */
BULK INSERT dbo.stg_hourly_intensities
FROM 'C:\Users\richa\FitbitData\C_hourlyIntensities_merged.csv'
WITH (
    FIRSTROW        = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    MAXERRORS       = 10
);
GO
PRINT '>> BULK INSERT: stg_hourly_intensities  (' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows)';

/* ── hourly_steps ────────────────────────────────────────────────────────── */
BULK INSERT dbo.stg_hourly_steps
FROM 'C:\Users\richa\FitbitData\C_hourlySteps_merged.csv'
WITH (
    FIRSTROW        = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    MAXERRORS       = 10
);
GO
PRINT '>> BULK INSERT: stg_hourly_steps  (' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows)';

/* ── sleep_day ───────────────────────────────────────────────────────────── */
BULK INSERT dbo.stg_sleep_day
FROM 'C:\Users\richa\FitbitData\C_sleepDay_merged.csv'
WITH (
    FIRSTROW        = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    MAXERRORS       = 10
);
GO
PRINT '>> BULK INSERT: stg_sleep_day  (' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows)';

/* ── weight_log ──────────────────────────────────────────────────────────── */
BULK INSERT dbo.stg_weight_log
FROM 'C:\Users\richa\FitbitData\C_weightLogInfo_merged.csv'
WITH (
    FIRSTROW        = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    MAXERRORS       = 10
);
GO
PRINT '>> BULK INSERT: stg_weight_log  (' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows)';


/* =============================================================================
   4.  PHASE 2 — INSERT INTO FINAL TABLES FROM STAGING
   Cast VARCHAR to correct types.
   Exclude all redundant _date / _hour columns.
   Convert "True"/"False" strings to BIT.
   Convert empty fat strings to NULL via NULLIF.
============================================================================= */

/* ── daily_activity ──────────────────────────────────────────────────────── */
INSERT INTO dbo.daily_activity (
    id, activitydate,
    totalsteps,
    totaldistance, trackerdistance, loggedactivitiesdistance,
    veryactivedistance, moderatelyactivedistance,
    lightactivedistance, sedentaryactivedistance,
    veryactiveminutes, fairlyactiveminutes,
    lightlyactiveminutes, sedentaryminutes,
    calories
)
SELECT
    CAST(id                         AS BIGINT),
    CAST(activitydate               AS DATETIME2(0)),
    CAST(totalsteps                 AS INT),
    CAST(totaldistance              AS FLOAT),
    CAST(trackerdistance            AS FLOAT),
    CAST(loggedactivitiesdistance   AS FLOAT),
    CAST(veryactivedistance         AS FLOAT),
    CAST(moderatelyactivedistance   AS FLOAT),
    CAST(lightactivedistance        AS FLOAT),
    CAST(sedentaryactivedistance    AS FLOAT),
    CAST(veryactiveminutes          AS INT),
    CAST(fairlyactiveminutes        AS INT),
    CAST(lightlyactiveminutes       AS INT),
    CAST(sedentaryminutes           AS INT),
    CAST(calories                   AS INT)
    -- activitydate_date and activitydate_hour intentionally excluded
FROM dbo.stg_daily_activity;

PRINT '>> Inserted daily_activity:     ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows';
GO

/* ── hourly_calories ─────────────────────────────────────────────────────── */
INSERT INTO dbo.hourly_calories (id, activityhour, calories)
SELECT
    CAST(id             AS BIGINT),
    CAST(activityhour   AS DATETIME2(0)),
    CAST(calories       AS INT)
    -- activityhour_date and activityhour_hour intentionally excluded
FROM dbo.stg_hourly_calories;

PRINT '>> Inserted hourly_calories:    ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows';
GO

/* ── hourly_intensities ──────────────────────────────────────────────────── */
INSERT INTO dbo.hourly_intensities (id, activityhour, totalintensity, averageintensity)
SELECT
    CAST(id                 AS BIGINT),
    CAST(activityhour       AS DATETIME2(0)),
    CAST(totalintensity     AS INT),
    CAST(averageintensity   AS FLOAT)
    -- activityhour_date and activityhour_hour intentionally excluded
FROM dbo.stg_hourly_intensities;

PRINT '>> Inserted hourly_intensities: ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows';
GO

/* ── hourly_steps ────────────────────────────────────────────────────────── */
INSERT INTO dbo.hourly_steps (id, activityhour, steptotal)
SELECT
    CAST(id             AS BIGINT),
    CAST(activityhour   AS DATETIME2(0)),
    CAST(steptotal      AS INT)
    -- activityhour_date and activityhour_hour intentionally excluded
FROM dbo.stg_hourly_steps;

PRINT '>> Inserted hourly_steps:       ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows';
GO

/* ── sleep_day ───────────────────────────────────────────────────────────── */
INSERT INTO dbo.sleep_day (id, sleepday, totalsleeprecords, totalminutesasleep, totaltimeinbed)
SELECT
    CAST(id                     AS BIGINT),
    CAST(sleepday               AS DATETIME2(0)),
    CAST(totalsleeprecords      AS INT),
    CAST(totalminutesasleep     AS INT),
    CAST(totaltimeinbed         AS INT)
    -- sleepday_date and sleepday_hour intentionally excluded
FROM dbo.stg_sleep_day;

PRINT '>> Inserted sleep_day:          ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows';
GO

/* ── weight_log ──────────────────────────────────────────────────────────── */
/*   Two conversions needed here that do not apply to other tables:
     1. fat    : CSV has empty string '' for NULL rows.
                 NULLIF(fat, '') converts '' to NULL before CAST.
     2. ismanualreport : CSV value is "True" or "False" (string).
                 Converted to BIT: True -> 1, False -> 0.              */
INSERT INTO dbo.weight_log (id, date, weightkg, weightpounds, fat, bmi, ismanualreport, logid)
SELECT
    CAST(id                                     AS BIGINT),
    CAST(date                                   AS DATETIME2(0)),
    CAST(weightkg                               AS FLOAT),
    CAST(weightpounds                           AS FLOAT),
    CAST(NULLIF(LTRIM(RTRIM(fat)), '')          AS FLOAT),      -- '' -> NULL
    CAST(bmi                                    AS FLOAT),
    CASE WHEN LTRIM(RTRIM(ismanualreport)) = 'True'
         THEN CAST(1 AS BIT)
         ELSE CAST(0 AS BIT)
    END,
    CAST(logid                                  AS BIGINT)
    -- date_date and date_hour intentionally excluded
FROM dbo.stg_weight_log;

PRINT '>> Inserted weight_log:         ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows';
GO


/* =============================================================================
   5.  INDEXES
   Applied after bulk load for maximum insert performance.
   The clustered PK indexes are already created in step 1.
   These are non-clustered secondary indexes for common query patterns.
============================================================================= */

CREATE NONCLUSTERED INDEX IX_da_activitydate
    ON dbo.daily_activity (activitydate);

CREATE NONCLUSTERED INDEX IX_hc_activityhour
    ON dbo.hourly_calories (activityhour);

CREATE NONCLUSTERED INDEX IX_hi_activityhour
    ON dbo.hourly_intensities (activityhour);

CREATE NONCLUSTERED INDEX IX_hs_activityhour
    ON dbo.hourly_steps (activityhour);

CREATE NONCLUSTERED INDEX IX_sd_sleepday
    ON dbo.sleep_day (sleepday);

CREATE NONCLUSTERED INDEX IX_wl_id_date
    ON dbo.weight_log (id, date);

PRINT '>> Indexes created';
GO


/* =============================================================================
   6.  ANALYTICAL VIEWS
============================================================================= */

IF OBJECT_ID('dbo.vw_daily_summary',   'V') IS NOT NULL DROP VIEW dbo.vw_daily_summary;
IF OBJECT_ID('dbo.vw_hourly_breakdown','V') IS NOT NULL DROP VIEW dbo.vw_hourly_breakdown;
GO

/* Daily activity + sleep joined on (id, date) */
CREATE VIEW dbo.vw_daily_summary AS
SELECT
    da.id,
    CAST(da.activitydate AS DATE)                           AS activity_date,
    da.totalsteps,
    da.totaldistance,
    da.calories,
    da.veryactiveminutes,
    da.fairlyactiveminutes,
    da.lightlyactiveminutes,
    da.sedentaryminutes,
    sd.totalsleeprecords,
    sd.totalminutesasleep,
    sd.totaltimeinbed,
    (sd.totaltimeinbed - sd.totalminutesasleep)             AS minutesawakeinbed
FROM
    dbo.daily_activity da
LEFT JOIN dbo.sleep_day sd
    ON  da.id                           = sd.id
    AND CAST(da.activitydate AS DATE)   = CAST(sd.sleepday AS DATE);
GO

/* Hourly combined view: calories + intensity + steps, with date/hour split */
CREATE VIEW dbo.vw_hourly_breakdown AS
SELECT
    hc.id,
    hc.activityhour,
    CAST(hc.activityhour AS DATE)                           AS activity_date,
    DATEPART(HOUR, hc.activityhour)                         AS hour_of_day,
    hc.calories,
    hi.totalintensity,
    hi.averageintensity,
    hs.steptotal
FROM
    dbo.hourly_calories hc
INNER JOIN dbo.hourly_intensities hi
    ON hc.id = hi.id AND hc.activityhour = hi.activityhour
INNER JOIN dbo.hourly_steps hs
    ON hc.id = hs.id AND hc.activityhour = hs.activityhour;
GO

PRINT '>> Views created';
GO


/* =============================================================================
   7.  DROP STAGING TABLES
   Remove staging tables now that final tables are loaded.
============================================================================= */

DROP TABLE IF EXISTS dbo.stg_daily_activity;
DROP TABLE IF EXISTS dbo.stg_hourly_calories;
DROP TABLE IF EXISTS dbo.stg_hourly_intensities;
DROP TABLE IF EXISTS dbo.stg_hourly_steps;
DROP TABLE IF EXISTS dbo.stg_sleep_day;
DROP TABLE IF EXISTS dbo.stg_weight_log;
GO

PRINT '>> Staging tables dropped';
GO


/* =============================================================================
   8.  VERIFICATION — expected row counts and spot-checks
============================================================================= */

PRINT '=== FINAL ROW COUNTS ===';

SELECT 'daily_activity'     AS [Table], COUNT(*) AS [Rows] FROM dbo.daily_activity     UNION ALL
SELECT 'hourly_calories',                COUNT(*)           FROM dbo.hourly_calories     UNION ALL
SELECT 'hourly_intensities',             COUNT(*)           FROM dbo.hourly_intensities  UNION ALL
SELECT 'hourly_steps',                   COUNT(*)           FROM dbo.hourly_steps        UNION ALL
SELECT 'sleep_day',                      COUNT(*)           FROM dbo.sleep_day           UNION ALL
SELECT 'weight_log',                     COUNT(*)           FROM dbo.weight_log;

/*
   Expected results:
   daily_activity       940
   hourly_calories    22099
   hourly_intensities 22099
   hourly_steps       22099
   sleep_day            410
   weight_log            67
*/

/* Spot-check: data quality flags from profiling */
PRINT '=== DATA QUALITY SPOT-CHECKS ===';

-- Should return 4 rows (non-wear days)
SELECT 'Non-wear days (calories=0, sedentary=1440)' AS [Check],
       COUNT(*) AS [Count]
FROM   dbo.daily_activity
WHERE  calories = 0 AND sedentaryminutes = 1440;

-- Should return 65 rows
SELECT 'weight_log rows with NULL fat' AS [Check],
       COUNT(*) AS [Count]
FROM   dbo.weight_log
WHERE  fat IS NULL;

-- Should return 2 rows (the only non-null fat values are 22.0 and 25.0)
SELECT 'weight_log non-null fat values' AS [Check],
       id, date, fat
FROM   dbo.weight_log
WHERE  fat IS NOT NULL;

-- Confirm ismanualreport loaded as BIT correctly
SELECT 'ismanualreport distinct values' AS [Check],
       ismanualreport,
       COUNT(*) AS [Count]
FROM   dbo.weight_log
GROUP  BY ismanualreport;

/* Sample view outputs */
SELECT TOP 5 * FROM dbo.vw_daily_summary    ORDER BY id, activity_date;
SELECT TOP 5 * FROM dbo.vw_hourly_breakdown ORDER BY id, activityhour;

GO

PRINT '>> Script completed successfully';

/* =============================================================================
   END OF SCRIPT
============================================================================= */
