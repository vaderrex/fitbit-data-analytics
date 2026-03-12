# Fitbit Fitness Tracker — SQL Database

A SQLite database (easily portable to PostgreSQL or MySQL) that loads 6 Fitbit CSV files directly into 6 corresponding tables, with validated constraints, performance indexes, and two pre-built analytical views.

---

## Contents

1. [Files Included](#1-files-included)
2. [Prerequisites](#2-prerequisites)
3. [Quick Start](#3-quick-start)
4. [Detailed Usage](#4-detailed-usage)
5. [Table Reference](#5-table-reference)
6. [Data Quality Notes](#6-data-quality-notes)
7. [Analytical Views](#7-analytical-views)
8. [Switching to PostgreSQL or MySQL](#8-switching-to-postgresql-or-mysql)
9. [Log File Reference](#9-log-file-reference)

---

## 1. Files Included

```
schema.sql          SQL DDL -- creates all 6 tables, indexes, and views
fitbit_ingest.py    Python ingestion script
README.md           This file

Required CSV files (place in the same directory, or use --csv-dir):
  C_dailyActivity_merged.csv
  C_hourlyCalories_merged.csv
  C_hourlyIntensities_merged.csv
  C_hourlySteps_merged.csv
  C_sleepDay_merged.csv
  C_weightLogInfo_merged.csv
```

---

## 2. Prerequisites

### Python version

Python 3.8 or higher.

### Libraries

```bash
pip install pandas sqlalchemy
```

For PostgreSQL, also install:

```bash
pip install psycopg2-binary
```

For MySQL, also install:

```bash
pip install pymysql
```

| Library | Min version | Purpose |
|---|---|---|
| pandas | 1.3+ | CSV loading, cleaning, type coercion |
| sqlalchemy | 1.4+ | Database abstraction, bulk insert |
| psycopg2-binary | 2.9+ | PostgreSQL driver (optional) |
| pymysql | 1.0+ | MySQL driver (optional) |

---

## 3. Quick Start

Run everything with defaults (SQLite, CSVs in current directory):

```bash
python fitbit_ingest.py
```

This will:
1. Create `fitbit_tracker.db` in the current directory
2. Apply the schema from `schema.sql`
3. Load all 6 CSV files into their respective tables
4. Write a full log to `fitbit_ingest.log`

Verify the result:

```bash
sqlite3 fitbit_tracker.db ".tables"
sqlite3 fitbit_tracker.db "SELECT COUNT(*) FROM daily_activity;"
sqlite3 fitbit_tracker.db "SELECT COUNT(*) FROM hourly_calories;"
sqlite3 fitbit_tracker.db "SELECT COUNT(*) FROM hourly_intensities;"
sqlite3 fitbit_tracker.db "SELECT COUNT(*) FROM hourly_steps;"
sqlite3 fitbit_tracker.db "SELECT COUNT(*) FROM sleep_day;"
sqlite3 fitbit_tracker.db "SELECT COUNT(*) FROM weight_log;"
```

Expected row counts:

| Table | Expected rows |
|---|---|
| daily_activity | 940 |
| hourly_calories | 22,099 |
| hourly_intensities | 22,099 |
| hourly_steps | 22,099 |
| sleep_day | 410 |
| weight_log | 67 |

---

## 4. Detailed Usage

```
python fitbit_ingest.py [options]

Options:
  --db          DATABASE_URL   SQLAlchemy connection URL
                               Default: sqlite:///fitbit_tracker.db

  --csv-dir     PATH           Directory containing the 6 CSV files
                               Default: . (current directory)

  --schema      PATH           Path to the DDL schema file
                               Default: schema.sql

  --log         PATH           Path for the log output file
                               Default: fitbit_ingest.log

  --chunk-size  INTEGER        Number of rows per INSERT batch
                               Default: 500

  -h, --help                   Show this help message and exit
```

### Examples

Load CSVs from a specific folder:
```bash
python fitbit_ingest.py --csv-dir /data/fitbit
```

Use a custom database file name:
```bash
python fitbit_ingest.py --db sqlite:///my_project.db
```

Use a larger batch size for faster inserts:
```bash
python fitbit_ingest.py --chunk-size 1000
```

---

## 5. Table Reference

Each table maps directly to one source CSV file. The script drops 8 redundant derived columns that the source system pre-computed from base datetime fields (these are re-available at query time via SQLite date functions).

### Columns dropped from every table

| Original column | Present in | Reason dropped |
|---|---|---|
| `activitydate_date` | daily_activity | Duplicate of DATE(activitydate) |
| `activitydate_hour` | daily_activity | Always 0 in every row |
| `activityhour_date` | hourly_calories, hourly_intensities, hourly_steps | Duplicate of DATE(activityhour) |
| `activityhour_hour` | hourly_calories, hourly_intensities, hourly_steps | Duplicate of STRFTIME('%H', activityhour) |
| `sleepday_date` | sleep_day | Duplicate of DATE(sleepday) |
| `sleepday_hour` | sleep_day | Always 0 in every row |
| `date_date` | weight_log | Duplicate of DATE(date) |
| `date_hour` | weight_log | Duplicate of STRFTIME('%H', date) |

### daily_activity

Primary key: `(id, activitydate)`

| Column | Type | Nullable | Notes |
|---|---|---|---|
| id | INTEGER | NO | 10-digit Fitbit device ID |
| activitydate | DATETIME | NO | Date of activity record |
| totalsteps | INTEGER | NO | Total steps for the day |
| totaldistance | REAL | NO | Total distance (km) |
| trackerdistance | REAL | NO | Distance tracked by device (km) |
| loggedactivitiesdistance | REAL | NO | Manually logged distance (km) |
| veryactivedistance | REAL | NO | Distance in very active zone (km) |
| moderatelyactivedistance | REAL | NO | Distance in moderate zone (km) |
| lightactivedistance | REAL | NO | Distance in light active zone (km) |
| sedentaryactivedistance | REAL | NO | Distance while sedentary (km) |
| veryactiveminutes | INTEGER | NO | Minutes in very active zone |
| fairlyactiveminutes | INTEGER | NO | Minutes in fairly active zone |
| lightlyactiveminutes | INTEGER | NO | Minutes in lightly active zone |
| sedentaryminutes | INTEGER | NO | Sedentary minutes |
| calories | INTEGER | NO | Total calories burned |

### hourly_calories

Primary key: `(id, activityhour)`

| Column | Type | Nullable | Notes |
|---|---|---|---|
| id | INTEGER | NO | Fitbit device ID |
| activityhour | DATETIME | NO | Timestamp for the hour |
| calories | INTEGER | NO | Calories burned that hour |

### hourly_intensities

Primary key: `(id, activityhour)`

| Column | Type | Nullable | Notes |
|---|---|---|---|
| id | INTEGER | NO | Fitbit device ID |
| activityhour | DATETIME | NO | Timestamp for the hour |
| totalintensity | INTEGER | NO | Sum of per-minute intensity values |
| averageintensity | REAL | NO | totalintensity / 60 (device-computed) |

### hourly_steps

Primary key: `(id, activityhour)`

| Column | Type | Nullable | Notes |
|---|---|---|---|
| id | INTEGER | NO | Fitbit device ID |
| activityhour | DATETIME | NO | Timestamp for the hour |
| steptotal | INTEGER | NO | Total steps for the hour |

### sleep_day

Primary key: `(id, sleepday)`

| Column | Type | Nullable | Notes |
|---|---|---|---|
| id | INTEGER | NO | Fitbit device ID |
| sleepday | DATETIME | NO | Date of the sleep record |
| totalsleeprecords | INTEGER | NO | Number of sleep sessions that night |
| totalminutesasleep | INTEGER | NO | Total minutes asleep |
| totaltimeinbed | INTEGER | NO | Total time in bed (minutes) |

### weight_log

Primary key: `(id, date)`

| Column | Type | Nullable | Notes |
|---|---|---|---|
| id | INTEGER | NO | Fitbit device ID |
| date | DATETIME | NO | Timestamp of the weight measurement |
| weightkg | REAL | NO | Body weight (kg) |
| weightpounds | REAL | NO | Body weight (lbs) |
| fat | REAL | YES | Body fat percentage -- 97% NULL |
| bmi | REAL | NO | Body mass index |
| ismanualreport | INTEGER | NO | 1 = manual entry, 0 = auto-sync |
| logid | INTEGER | YES | Source reference ID (not a unique key) |

---

## 6. Data Quality Notes

These findings come from the data profiling phase. All affected rows are loaded; anomalies are written as WARNING entries in the log file.

| Table | Issue | Row count | What happens |
|---|---|---|---|
| daily_activity | calories=0 AND sedentaryminutes=1440 | 4 | Likely full non-wear days. Loaded with WARNING logged. Exclude from calorie averages if needed. |
| daily_activity | totalsteps=0 | 77 | Rest days or non-wear. Loaded with WARNING logged. |
| weight_log | fat column is NULL | 65 of 67 | Expected -- only 2 users ever recorded body fat. Column is defined NULLABLE. |
| weight_log | logid is not globally unique | 21 rows share values with other users | logid stored as reference column only. Never use as a join key. |
| All distance columns | IEEE 754 float noise (e.g., 1.8799999952...) | All rows | Stored as REAL. Apply ROUND(column, 4) in queries for display. |
| sleep_day | Only 24 of 33 users have records | 9 users absent | Not a data error -- some users do not wear the device at night. Use LEFT JOIN from daily_activity to sleep_day. |
| weight_log | Only 8 of 33 users have records | 25 users absent | Not a data error -- weight logging is opt-in. |

---

## 7. Analytical Views

Two views are created automatically by `schema.sql`.

### vw_daily_summary

Joins `daily_activity` and `sleep_day` on `(id, DATE(activitydate) = DATE(sleepday))`. Uses LEFT JOIN so all 940 activity rows are preserved even when no matching sleep record exists.

```sql
-- Daily activity and sleep for one user
SELECT *
FROM   vw_daily_summary
WHERE  id = 1503960366
ORDER  BY activity_date;

-- Average sleep by user (users with sleep data only)
SELECT   id,
         AVG(totalminutesasleep) AS avg_sleep_min,
         AVG(totaltimeinbed)     AS avg_in_bed_min
FROM     vw_daily_summary
WHERE    totalminutesasleep IS NOT NULL
GROUP BY id;
```

### vw_hourly_breakdown

Inner-joins all three hourly tables on `(id, activityhour)` and pre-extracts `activity_date` and `hour_of_day` for time-of-day analysis.

```sql
-- Average calories burned by hour of day across all users
SELECT   hour_of_day,
         AVG(calories)    AS avg_calories,
         AVG(steptotal)   AS avg_steps
FROM     vw_hourly_breakdown
GROUP BY hour_of_day
ORDER BY hour_of_day;

-- Most active hours for a specific user
SELECT   hour_of_day,
         SUM(steptotal)   AS total_steps
FROM     vw_hourly_breakdown
WHERE    id = 1503960366
GROUP BY hour_of_day
ORDER BY total_steps DESC
LIMIT    5;
```

---

## 8. Switching to PostgreSQL or MySQL

The script is database-agnostic through SQLAlchemy. Only the `--db` connection string changes.

### PostgreSQL

```bash
python fitbit_ingest.py \
  --db "postgresql+psycopg2://username:password@localhost:5432/fitbit_db"
```

Schema changes required before running on PostgreSQL:
- Replace `INTEGER` with `BIGINT` for the `id` column (10-digit values exceed PostgreSQL `INTEGER` max of 2,147,483,647)
- Remove the `PRAGMA foreign_keys = ON;` line
- Replace `STRFTIME('%H', ...)` in views with `EXTRACT(HOUR FROM ...)::INTEGER`

### MySQL

```bash
python fitbit_ingest.py \
  --db "mysql+pymysql://username:password@localhost:3306/fitbit_db"
```

Schema changes required before running on MySQL:
- Replace `INTEGER` with `BIGINT` for the `id` column
- Replace `REAL` with `DOUBLE`
- Remove the `PRAGMA` line
- Replace `STRFTIME('%H', ...)` in views with `HOUR(...)`

---

## 9. Log File Reference

The script writes to `fitbit_ingest.log` (or the path you specify with `--log`).

| Level | Meaning |
|---|---|
| INFO | Normal progress -- rows loaded, schema applied, summary counts |
| WARNING | Data quality flag or duplicate rows dropped (data still loaded) |
| ERROR | A row or chunk failed to insert -- includes the row content and SQL error |
| DEBUG | Verbose detail -- column drops, chunk progress, DDL execution |

A non-zero exit code (`sys.exit(1)`) is returned if any rows fail to insert. This makes the script safe to use in CI/CD pipelines or shell scripts that check `$?`.

---

*Data sourced from Fitbit device exports covering 33 users, 31 days (2016-04-12 to 2016-05-12), totalling 45,615 source rows across 6 CSV files.*
