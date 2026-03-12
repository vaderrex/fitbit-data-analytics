#!/usr/bin/env python3
"""
fitbit_ingest.py
================
Ingests 6 Fitbit CSV files into a SQLite database (configurable for
PostgreSQL / MySQL via the --db flag).

Each CSV maps directly to its own table with no normalization:
  C_dailyActivity_merged.csv      --> daily_activity
  C_hourlyCalories_merged.csv     --> hourly_calories
  C_hourlyIntensities_merged.csv  --> hourly_intensities
  C_hourlySteps_merged.csv        --> hourly_steps
  C_sleepDay_merged.csv           --> sleep_day
  C_weightLogInfo_merged.csv      --> weight_log

Usage
-----
  python fitbit_ingest.py                          # SQLite default
  python fitbit_ingest.py --db sqlite:///my.db --csv-dir /data/fitbit
  python fitbit_ingest.py --db postgresql+psycopg2://user:pw@host/db

Run  python fitbit_ingest.py --help  for all options.

Requirements
------------
  pip install pandas sqlalchemy
  pip install psycopg2-binary   # PostgreSQL only
  pip install pymysql           # MySQL only
"""

import argparse
import logging
import sys
from pathlib import Path

import pandas as pd
from sqlalchemy import create_engine, text
from sqlalchemy.exc import SQLAlchemyError


# ──────────────────────────────────────────────────────────────────
# DEFAULTS
# ──────────────────────────────────────────────────────────────────
DEFAULT_DB_URL   = "sqlite:///fitbit_tracker.db"
DEFAULT_CSV_DIR  = "."
DEFAULT_LOG_FILE = "fitbit_ingest.log"
DEFAULT_CHUNK    = 500

# Maps table name --> source CSV filename
CSV_MAP = {
    "daily_activity":     "C_dailyActivity_merged.csv",
    "hourly_calories":    "C_hourlyCalories_merged.csv",
    "hourly_intensities": "C_hourlyIntensities_merged.csv",
    "hourly_steps":       "C_hourlySteps_merged.csv",
    "sleep_day":          "C_sleepDay_merged.csv",
    "weight_log":         "C_weightLogInfo_merged.csv",
}

# Redundant derived columns present in the CSVs -- dropped on load.
# These are pre-split date/hour columns that duplicate the base
# datetime field and provide no additional information.
DROP_COLS = {
    "daily_activity":     ["activitydate_date",  "activitydate_hour"],
    "hourly_calories":    ["activityhour_date",  "activityhour_hour"],
    "hourly_intensities": ["activityhour_date",  "activityhour_hour"],
    "hourly_steps":       ["activityhour_date",  "activityhour_hour"],
    "sleep_day":          ["sleepday_date",       "sleepday_hour"],
    "weight_log":         ["date_date",           "date_hour"],
}

# Columns to coerce to datetime string (ISO 8601) for DB storage
DATETIME_COLS = {
    "daily_activity":     ["activitydate"],
    "hourly_calories":    ["activityhour"],
    "hourly_intensities": ["activityhour"],
    "hourly_steps":       ["activityhour"],
    "sleep_day":          ["sleepday"],
    "weight_log":         ["date"],
}

# Data quality thresholds that trigger a WARNING (rows are kept)
DQ_CHECKS = {
    "daily_activity": [
        ("calories == 0 and sedentaryminutes == 1440",
         "Non-wear day suspected (calories=0, sedentary=1440min)"),
        ("totalsteps == 0",
         "Zero steps recorded (rest day or non-wear)"),
    ],
    "weight_log": [
        ("fat.isna()",
         "fat column is NULL (97% missing -- expected)"),
    ],
}


# ──────────────────────────────────────────────────────────────────
# LOGGING
# ──────────────────────────────────────────────────────────────────
def setup_logging(log_file: str) -> logging.Logger:
    logger = logging.getLogger("fitbit_ingest")
    logger.setLevel(logging.DEBUG)
    fmt = logging.Formatter(
        "%(asctime)s  [%(levelname)-8s]  %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
    )
    ch = logging.StreamHandler(sys.stdout)
    ch.setLevel(logging.INFO)
    ch.setFormatter(fmt)

    fh = logging.FileHandler(log_file, encoding="utf-8")
    fh.setLevel(logging.DEBUG)
    fh.setFormatter(fmt)

    logger.addHandler(ch)
    logger.addHandler(fh)
    return logger


# ──────────────────────────────────────────────────────────────────
# LOAD & CLEAN
# ──────────────────────────────────────────────────────────────────
def load_csv(table: str, path: Path, logger: logging.Logger) -> pd.DataFrame:
    """
    Read a CSV file, drop redundant derived columns, normalise
    datetime fields to ISO 8601, convert boolean to int, and
    log any data quality warnings.
    """
    logger.debug(f"Reading  {path}")
    df = pd.read_csv(path)
    original_rows = len(df)

    # ── Drop redundant columns ───────────────────────────────────
    drop = [c for c in DROP_COLS.get(table, []) if c in df.columns]
    if drop:
        df.drop(columns=drop, inplace=True)
        logger.debug(f"  [{table}] Dropped columns: {drop}")

    # ── Strip whitespace from string columns ─────────────────────
    for col in df.select_dtypes(include="object").columns:
        df[col] = df[col].str.strip()

    # ── Normalise datetime columns to ISO string ─────────────────
    for col in DATETIME_COLS.get(table, []):
        if col in df.columns:
            df[col] = pd.to_datetime(df[col]).dt.strftime("%Y-%m-%d %H:%M:%S")

    # ── Convert boolean columns to int (SQLite / MySQL compat) ───
    bool_cols = df.select_dtypes(include="bool").columns.tolist()
    for col in bool_cols:
        df[col] = df[col].astype(int)
        logger.debug(f"  [{table}] Converted bool column '{col}' to int")

    # ── Drop fully duplicate rows (defensive) ────────────────────
    before = len(df)
    df.drop_duplicates(inplace=True)
    dupes = before - len(df)
    if dupes:
        logger.warning(f"  [{table}] Dropped {dupes} duplicate row(s)")

    # ── Data quality checks (log warnings, keep rows) ────────────
    for expr, msg in DQ_CHECKS.get(table, []):
        try:
            flagged = df.query(expr) if "isna" not in expr else df[df["fat"].isna()]
            count   = len(flagged)
            if count:
                logger.warning(f"  [{table}] DQ WARNING -- {count} row(s): {msg}")
        except Exception:
            pass  # Non-fatal; query might fail on schema differences

    logger.info(f"  [{table}] Loaded {original_rows} rows, {len(df)} after cleaning")
    return df


# ──────────────────────────────────────────────────────────────────
# SCHEMA CREATION
# ──────────────────────────────────────────────────────────────────
def apply_schema(engine, schema_path: Path, logger: logging.Logger) -> None:
    """Execute every DDL statement in schema.sql."""
    if not schema_path.exists():
        logger.error(f"Schema file not found: {schema_path}")
        sys.exit(1)

    ddl = schema_path.read_text(encoding="utf-8")
    with engine.connect() as conn:
        for raw_stmt in ddl.split(";"):
            # Skip empty or comment-only blocks
            lines = [ln.strip() for ln in raw_stmt.splitlines() if ln.strip()]
            if not lines or all(ln.startswith("--") for ln in lines):
                continue
            stmt = raw_stmt.strip()
            if not stmt:
                continue
            try:
                conn.execute(text(stmt))
            except SQLAlchemyError as exc:
                # PRAGMA errors on non-SQLite backends are expected; log and continue
                logger.debug(f"  DDL note (may be safe to ignore): {exc}")
        conn.commit()
    logger.info("Schema applied successfully")


# ──────────────────────────────────────────────────────────────────
# INGEST
# ──────────────────────────────────────────────────────────────────
def ingest_table(
    df: pd.DataFrame,
    table: str,
    engine,
    logger: logging.Logger,
    chunksize: int,
) -> dict:
    """
    Insert a DataFrame into the named table in chunks.
    On a chunk failure, retries row-by-row for maximum data recovery.
    Returns a summary dict with success/error counts.
    """
    total      = len(df)
    success    = 0
    errors     = 0
    failed_rows = []

    for start in range(0, total, chunksize):
        chunk = df.iloc[start : start + chunksize].copy()
        try:
            chunk.to_sql(
                table,
                con=engine,
                if_exists="append",
                index=False,
                method="multi",
            )
            success += len(chunk)
            logger.debug(
                f"  [{table}] Chunk OK  rows {start}--{start + len(chunk) - 1}"
            )
        except SQLAlchemyError as exc:
            logger.error(
                f"  [{table}] Chunk FAILED rows {start}--{start + len(chunk) - 1}: {exc}"
            )
            # Row-level retry for maximum recovery
            for _, row in chunk.iterrows():
                try:
                    pd.DataFrame([row]).to_sql(
                        table,
                        con=engine,
                        if_exists="append",
                        index=False,
                        method="multi",
                    )
                    success += 1
                except SQLAlchemyError as row_exc:
                    errors += 1
                    failed_rows.append(
                        {"table": table, "row": row.to_dict(), "error": str(row_exc)}
                    )
                    logger.error(
                        f"  [{table}] ROW FAILED: {row.to_dict()} -- {row_exc}"
                    )

    return {
        "table":       table,
        "total":       total,
        "success":     success,
        "errors":      errors,
        "failed_rows": failed_rows,
    }


# ──────────────────────────────────────────────────────────────────
# MAIN
# ──────────────────────────────────────────────────────────────────
def main() -> None:
    parser = argparse.ArgumentParser(
        description="Ingest 6 Fitbit CSV files into a SQL database"
    )
    parser.add_argument(
        "--db", default=DEFAULT_DB_URL,
        help=f"SQLAlchemy database URL  (default: {DEFAULT_DB_URL})",
    )
    parser.add_argument(
        "--csv-dir", default=DEFAULT_CSV_DIR,
        help="Directory containing the 6 CSV files  (default: current dir)",
    )
    parser.add_argument(
        "--schema", default="schema.sql",
        help="Path to the DDL schema file  (default: schema.sql)",
    )
    parser.add_argument(
        "--log", default=DEFAULT_LOG_FILE,
        help=f"Log file path  (default: {DEFAULT_LOG_FILE})",
    )
    parser.add_argument(
        "--chunk-size", type=int, default=DEFAULT_CHUNK,
        help=f"Rows per INSERT batch  (default: {DEFAULT_CHUNK})",
    )
    args = parser.parse_args()

    logger = setup_logging(args.log)
    logger.info("=" * 62)
    logger.info("Fitbit CSV Ingest -- START")
    logger.info(f"  Target DB   : {args.db}")
    logger.info(f"  CSV dir     : {args.csv_dir}")
    logger.info(f"  Schema file : {args.schema}")
    logger.info(f"  Chunk size  : {args.chunk_size}")
    logger.info("=" * 62)

    csv_dir     = Path(args.csv_dir)
    schema_path = Path(args.schema)

    # ── Verify all CSVs are present ──────────────────────────────
    missing = [f for f in CSV_MAP.values() if not (csv_dir / f).exists()]
    if missing:
        logger.error(f"Missing CSV file(s) in '{csv_dir}': {missing}")
        sys.exit(1)

    # ── Connect to database ──────────────────────────────────────
    try:
        engine = create_engine(args.db, echo=False)
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        logger.info("Database connection OK")
    except SQLAlchemyError as exc:
        logger.error(f"Cannot connect to database: {exc}")
        sys.exit(1)

    # ── Apply DDL schema ─────────────────────────────────────────
    apply_schema(engine, schema_path, logger)

    # ── Load and clean each CSV ──────────────────────────────────
    logger.info("")
    logger.info("── LOADING CSVs " + "─" * 46)
    dataframes = {
        table: load_csv(table, csv_dir / fname, logger)
        for table, fname in CSV_MAP.items()
    }

    # ── Ingest each table ────────────────────────────────────────
    logger.info("")
    logger.info("── INGESTING " + "─" * 49)
    results = []
    for table, df in dataframes.items():
        logger.info(f"  Inserting {len(df):>6} rows --> [{table}] ...")
        result = ingest_table(df, table, engine, logger, args.chunk_size)
        results.append(result)
        status = "OK" if result["errors"] == 0 else f"{result['errors']} ERRORS"
        logger.info(
            f"  [{table}]  {result['success']}/{result['total']} rows loaded  [{status}]"
        )

    # ── Final summary ────────────────────────────────────────────
    logger.info("")
    logger.info("=" * 62)
    logger.info("SUMMARY")
    logger.info("=" * 62)
    total_rows = sum(r["total"]   for r in results)
    total_ok   = sum(r["success"] for r in results)
    total_fail = sum(r["errors"]  for r in results)

    for r in results:
        flag = "OK  " if r["errors"] == 0 else "FAIL"
        logger.info(
            f"  [{flag}]  {r['table']:<25}  "
            f"{r['success']:>6}/{r['total']:>6} rows"
        )
    logger.info("-" * 62)
    logger.info(f"  TOTAL : {total_ok}/{total_rows} rows loaded,  {total_fail} failed")

    if total_fail:
        logger.warning(f"  Review {args.log} for details on failed rows")

    logger.info("=" * 62)
    logger.info("Fitbit CSV Ingest -- COMPLETE")

    sys.exit(1 if total_fail else 0)


if __name__ == "__main__":
    main()
