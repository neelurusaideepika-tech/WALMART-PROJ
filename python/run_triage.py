"""
run_triage.py

Loads the sample pipeline-failure log data into Snowflake and runs
the Cortex AI triage pipeline (classification + summarization),
then prints the resulting triage table.

This is meant to be the "glue" script that would sit inside an
Airflow task or be invoked from an agentic observability system
(see the Agentic Data Pipeline Observability System project) --
here it's runnable standalone so the Cortex AI piece can be
demoed and verified independently.

Usage:
    python run_triage.py --load-sample-data
    python run_triage.py --triage-only

Requires environment variables (see .env.example):
    SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PASSWORD,
    SNOWFLAKE_WAREHOUSE, SNOWFLAKE_DATABASE, SNOWFLAKE_SCHEMA
"""

import argparse
import csv
import os
import sys
from pathlib import Path

import snowflake.connector
from snowflake.connector.pandas_tools import write_pandas
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
SQL_DIR = ROOT / "sql"
SAMPLE_CSV = ROOT / "sample_data" / "sample_failures.csv"


def get_connection():
    required = [
        "SNOWFLAKE_ACCOUNT", "SNOWFLAKE_USER", "SNOWFLAKE_PASSWORD",
        "SNOWFLAKE_WAREHOUSE", "SNOWFLAKE_DATABASE", "SNOWFLAKE_SCHEMA",
    ]
    missing = [v for v in required if not os.environ.get(v)]
    if missing:
        sys.exit(
            f"Missing required environment variables: {', '.join(missing)}\n"
            f"Copy .env.example to .env, fill in your Snowflake trial "
            f"account details, and `export $(cat .env | xargs)` before running."
        )

    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user=os.environ["SNOWFLAKE_USER"],
        password=os.environ["SNOWFLAKE_PASSWORD"],
        warehouse=os.environ["SNOWFLAKE_WAREHOUSE"],
        database=os.environ["SNOWFLAKE_DATABASE"],
        schema=os.environ["SNOWFLAKE_SCHEMA"],
    )


def run_sql_file(cur, path: Path):
    sql_text = path.read_text()
    # naive statement split on semicolons at end of line; fine for this demo's SQL
    statements = [s.strip() for s in sql_text.split(";") if s.strip() and not s.strip().startswith("--")]
    for stmt in statements:
        if stmt.strip().lstrip("-").strip() == "":
            continue
        print(f"--- running statement from {path.name} ---")
        cur.execute(stmt)


def load_sample_data(conn):
    df = pd.read_csv(SAMPLE_CSV, parse_dates=["failure_timestamp"])
    df.columns = [c.upper() for c in df.columns]
    success, nchunks, nrows, _ = write_pandas(conn, df, "PIPELINE_FAILURES")
    print(f"Loaded {nrows} rows into PIPELINE_FAILURES (success={success})")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--load-sample-data", action="store_true",
                         help="(Re)create tables and load sample_failures.csv")
    parser.add_argument("--triage-only", action="store_true",
                         help="Skip setup/load and just run the Cortex triage SQL")
    args = parser.parse_args()

    conn = get_connection()
    cur = conn.cursor()

    if args.load_sample_data or not args.triage_only:
        run_sql_file(cur, SQL_DIR / "01_setup_tables.sql")
        load_sample_data(conn)

    run_sql_file(cur, SQL_DIR / "02_cortex_triage.sql")

    cur.execute("""
        SELECT failure_id, pipeline_name, check_name, failure_category,
               severity, plain_english_summary, suggested_next_step
        FROM PIPELINE_FAILURE_TRIAGE
        ORDER BY failure_id
    """)
    rows = cur.fetchall()
    cols = [c[0] for c in cur.description]
    result_df = pd.DataFrame(rows, columns=cols)
    pd.set_option("display.max_colwidth", 80)
    print("\n=== Cortex AI Triage Results ===\n")
    print(result_df.to_string(index=False))

    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
