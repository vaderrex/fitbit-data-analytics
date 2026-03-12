-- ================================================================
-- Fitbit Fitness Tracker Database -- DDL Script
-- Target  : SQLite  (compatible with PostgreSQL / MySQL, see notes)
-- Tables  : 6  (one per source CSV file, no normalization applied)
-- Created : 2026-03-04
-- ================================================================
--
-- REDUNDANT COLUMNS DROPPED FROM EVERY TABLE
--   The source CSVs contain pre-split derived columns that add no
--   new information and are therefore dropped:
--     activitydate_date   (date portion of activitydate)
--     activitydate_hour   (always 0 in every row)
--     activityhour_date   (date portion of activityhour)
--     activityhour_hour   (integer hour extracted from activityhour)
--     sleepday_date       (date portion of sleepday)
--     sleepday_hour       (always 0 in every row)
--     date_date           (date portion of weight_log.date)
--     date_hour           (integer hour of weight_log.date)
--
-- PRIMARY KEY STRATEGY
--   Every table uses a composite PK on (id, <datetime_col>).
--   This was validated as unique across all 6 source files.
--   Exception: weight_log -- logid is NOT globally unique because
--   multiple users share the same logid value (Unix midnight epoch
--   timestamps collide across users). The composite (id, date) is
--   used as PK instead. logid is retained as a reference column.
--
-- PostgreSQL / MySQL compatibility notes
--   - Replace INTEGER with BIGINT for the id column (10-digit Fitbit
--     device IDs exceed PostgreSQL INTEGER max of 2,147,483,647).
--   - Replace REAL with DOUBLE PRECISION (PG) or DOUBLE (MySQL).
--   - Remove the PRAGMA line (SQLite-only syntax).
--   - For MySQL BOOLEAN support use TINYINT(1) for ismanualreport.
-- ================================================================

PRAGMA foreign_keys = ON;


-- ----------------------------------------------------------------
-- TABLE: daily_activity
-- Source : C_dailyActivity_merged.csv
-- Rows   : 940
-- PK     : (id, activitydate)  -- confirmed unique in profiling
-- Dropped: activitydate_date, activitydate_hour (constant = 0)
--
-- Data quality flags (rows kept, warnings logged on import):
--   4 rows  calories=0 AND sedentaryminutes=1440 (non-wear days)
--   77 rows totalsteps=0 (rest days or non-wear)
-- ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS daily_activity (

    id                          INTEGER     NOT NULL,
    activitydate                DATETIME    NOT NULL,

    totalsteps                  INTEGER     NOT NULL    DEFAULT 0,
    totaldistance               REAL        NOT NULL    DEFAULT 0.0,
    trackerdistance             REAL        NOT NULL    DEFAULT 0.0,
    loggedactivitiesdistance    REAL        NOT NULL    DEFAULT 0.0,
    veryactivedistance          REAL        NOT NULL    DEFAULT 0.0,
    moderatelyactivedistance    REAL        NOT NULL    DEFAULT 0.0,
    lightactivedistance         REAL        NOT NULL    DEFAULT 0.0,
    sedentaryactivedistance     REAL        NOT NULL    DEFAULT 0.0,

    veryactiveminutes           INTEGER     NOT NULL    DEFAULT 0,
    fairlyactiveminutes         INTEGER     NOT NULL    DEFAULT 0,
    lightlyactiveminutes        INTEGER     NOT NULL    DEFAULT 0,
    sedentaryminutes            INTEGER     NOT NULL    DEFAULT 0,

    calories                    INTEGER     NOT NULL    DEFAULT 0,

    CONSTRAINT pk_daily_activity
        PRIMARY KEY (id, activitydate),

    CONSTRAINT chk_da_steps_nn
        CHECK (totalsteps >= 0),

    CONSTRAINT chk_da_calories_nn
        CHECK (calories >= 0),

    CONSTRAINT chk_da_distances_nn
        CHECK (
            totaldistance            >= 0 AND
            trackerdistance          >= 0 AND
            loggedactivitiesdistance >= 0 AND
            veryactivedistance       >= 0 AND
            moderatelyactivedistance >= 0 AND
            lightactivedistance      >= 0 AND
            sedentaryactivedistance  >= 0
        ),

    CONSTRAINT chk_da_minutes_nn
        CHECK (
            veryactiveminutes    >= 0 AND
            fairlyactiveminutes  >= 0 AND
            lightlyactiveminutes >= 0 AND
            sedentaryminutes     >= 0
        ),

    CONSTRAINT chk_da_minutes_max
        CHECK (
            veryactiveminutes + fairlyactiveminutes +
            lightlyactiveminutes + sedentaryminutes <= 1440
        )
);


-- ----------------------------------------------------------------
-- TABLE: hourly_calories
-- Source : C_hourlyCalories_merged.csv
-- Rows   : 22,099
-- PK     : (id, activityhour)  -- confirmed unique in profiling
-- Dropped: activityhour_date, activityhour_hour
-- ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS hourly_calories (

    id              INTEGER     NOT NULL,
    activityhour    DATETIME    NOT NULL,
    calories        INTEGER     NOT NULL    DEFAULT 0,

    CONSTRAINT pk_hourly_calories
        PRIMARY KEY (id, activityhour),

    CONSTRAINT chk_hc_calories_nn
        CHECK (calories >= 0)
);


-- ----------------------------------------------------------------
-- TABLE: hourly_intensities
-- Source : C_hourlyIntensities_merged.csv
-- Rows   : 22,099
-- PK     : (id, activityhour)  -- confirmed unique in profiling
-- Dropped: activityhour_date, activityhour_hour
--
-- Note: averageintensity = totalintensity / 60 (computed by device
-- firmware). Both columns are retained as supplied.
-- ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS hourly_intensities (

    id                  INTEGER     NOT NULL,
    activityhour        DATETIME    NOT NULL,
    totalintensity      INTEGER     NOT NULL    DEFAULT 0,
    averageintensity    REAL        NOT NULL    DEFAULT 0.0,

    CONSTRAINT pk_hourly_intensities
        PRIMARY KEY (id, activityhour),

    CONSTRAINT chk_hi_intensity_nn
        CHECK (totalintensity >= 0 AND averageintensity >= 0.0)
);


-- ----------------------------------------------------------------
-- TABLE: hourly_steps
-- Source : C_hourlySteps_merged.csv
-- Rows   : 22,099
-- PK     : (id, activityhour)  -- confirmed unique in profiling
-- Dropped: activityhour_date, activityhour_hour
-- ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS hourly_steps (

    id              INTEGER     NOT NULL,
    activityhour    DATETIME    NOT NULL,
    steptotal       INTEGER     NOT NULL    DEFAULT 0,

    CONSTRAINT pk_hourly_steps
        PRIMARY KEY (id, activityhour),

    CONSTRAINT chk_hs_steps_nn
        CHECK (steptotal >= 0)
);


-- ----------------------------------------------------------------
-- TABLE: sleep_day
-- Source : C_sleepDay_merged.csv
-- Rows   : 410
-- PK     : (id, sleepday)  -- confirmed unique in profiling
-- Dropped: sleepday_date, sleepday_hour (constant = 0)
--
-- Note: Only 24 of 33 users have sleep records. Not a data error --
-- some users do not wear the device at night.
-- ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sleep_day (

    id                      INTEGER     NOT NULL,
    sleepday                DATETIME    NOT NULL,
    totalsleeprecords       INTEGER     NOT NULL    DEFAULT 1,
    totalminutesasleep      INTEGER     NOT NULL    DEFAULT 0,
    totaltimeinbed          INTEGER     NOT NULL    DEFAULT 0,

    CONSTRAINT pk_sleep_day
        PRIMARY KEY (id, sleepday),

    CONSTRAINT chk_sd_records_positive
        CHECK (totalsleeprecords > 0),

    CONSTRAINT chk_sd_minutes_nn
        CHECK (totalminutesasleep >= 0 AND totaltimeinbed >= 0),

    CONSTRAINT chk_sd_timeinbed_gte_asleep
        CHECK (totaltimeinbed >= totalminutesasleep)
);


-- ----------------------------------------------------------------
-- TABLE: weight_log
-- Source : C_weightLogInfo_merged.csv
-- Rows   : 67
-- PK     : (id, date)  -- confirmed unique in profiling
--
-- IMPORTANT: logid is NOT used as PK. Multiple users share
-- identical logid values (Unix midnight epoch collision). It is
-- retained as a reference/audit column only.
--
-- Dropped: date_date, date_hour
--
-- Data quality note: fat is 97% NULL (65 of 67 rows). Column is
-- intentionally NULLABLE -- forcing NOT NULL would reject all rows.
-- Only 8 of 33 users have any weight log entries.
-- ----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS weight_log (

    id              INTEGER     NOT NULL,
    date            DATETIME    NOT NULL,
    weightkg        REAL        NOT NULL,
    weightpounds    REAL        NOT NULL,
    fat             REAL            NULL,   -- 97% NULL, nullable by design
    bmi             REAL        NOT NULL,
    ismanualreport  INTEGER     NOT NULL,   -- 1=TRUE (manual entry), 0=FALSE (auto-sync)
    logid           INTEGER         NULL,   -- NOT a PK, source reference only

    CONSTRAINT pk_weight_log
        PRIMARY KEY (id, date),

    CONSTRAINT chk_wl_weight_positive
        CHECK (weightkg > 0 AND weightpounds > 0),

    CONSTRAINT chk_wl_bmi_positive
        CHECK (bmi > 0),

    CONSTRAINT chk_wl_fat_range
        CHECK (fat IS NULL OR (fat > 0 AND fat < 100)),

    CONSTRAINT chk_wl_ismanual
        CHECK (ismanualreport IN (0, 1))
);


-- ================================================================
-- INDEXES
-- Applied to the most common filter and join columns.
-- ================================================================

CREATE INDEX IF NOT EXISTS idx_da_activitydate
    ON daily_activity (activitydate);

CREATE INDEX IF NOT EXISTS idx_hc_id_activityhour
    ON hourly_calories (id, activityhour);

CREATE INDEX IF NOT EXISTS idx_hi_id_activityhour
    ON hourly_intensities (id, activityhour);

CREATE INDEX IF NOT EXISTS idx_hs_id_activityhour
    ON hourly_steps (id, activityhour);

CREATE INDEX IF NOT EXISTS idx_sd_sleepday
    ON sleep_day (sleepday);

CREATE INDEX IF NOT EXISTS idx_wl_id_date
    ON weight_log (id, date);


-- ================================================================
-- VIEWS
-- Pre-built for common analytical queries.
-- ================================================================

-- Daily activity joined with sleep data (LEFT JOIN preserves all
-- activity rows even when no sleep record exists for that day)
CREATE VIEW IF NOT EXISTS vw_daily_summary AS
SELECT
    da.id,
    DATE(da.activitydate)                               AS activity_date,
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
    (sd.totaltimeinbed - sd.totalminutesasleep)         AS minutesawakeinbed
FROM
    daily_activity da
LEFT JOIN sleep_day sd
    ON  da.id                   = sd.id
    AND DATE(da.activitydate)   = DATE(sd.sleepday);


-- Hourly breakdown joining all three hourly tables for a single
-- unified hourly view with date and hour columns pre-extracted
CREATE VIEW IF NOT EXISTS vw_hourly_breakdown AS
SELECT
    hc.id,
    hc.activityhour,
    DATE(hc.activityhour)                               AS activity_date,
    CAST(STRFTIME('%H', hc.activityhour) AS INTEGER)    AS hour_of_day,
    hc.calories,
    hi.totalintensity,
    hi.averageintensity,
    hs.steptotal
FROM
    hourly_calories hc
INNER JOIN hourly_intensities hi
    ON hc.id = hi.id AND hc.activityhour = hi.activityhour
INNER JOIN hourly_steps hs
    ON hc.id = hs.id AND hc.activityhour = hs.activityhour;


-- ================================================================
-- END OF SCHEMA
-- ================================================================
