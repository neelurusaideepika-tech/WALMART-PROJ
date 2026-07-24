# Cortex AI Data Quality Triage Assistant

A small proof-of-concept that uses **Snowflake Cortex AI** to automatically
read raw data-pipeline failure logs (the kind produced by dbt schema tests,
Great Expectations checkpoints, and Airflow task logs) and turn them into
structured, plain-English triage output — category, severity, a summary a
non-technical stakeholder can understand, and a concrete next step for the
on-call engineer.

It's designed as a companion piece to a broader
[Agentic Data Pipeline Observability System](../agentic-pipeline-observability)
project: this repo focuses specifically on proving out the Cortex AI layer in
isolation, with no external orchestration required to run it.

## Why this exists

Data quality incidents (schema drift, null spikes, referential integrity
breaks, duplicate records) generate raw logs that take a human several
minutes to read and interpret. This project shows how Snowflake's built-in
LLM functions can do that first pass automatically, directly inside the
warehouse, with no separate vector database or model-hosting infrastructure.

## Architecture

```
dbt / Great Expectations / Airflow logs
              |
              v
     PIPELINE_FAILURES table (raw)
              |
              v
   SNOWFLAKE.CORTEX.CLASSIFY_TEXT   -->  failure_category, severity
              |
              v
   SNOWFLAKE.CORTEX.COMPLETE        -->  plain_english_summary,
              |                          suggested_next_step
              v
   PIPELINE_FAILURE_TRIAGE table (structured output)
              |
              v
   DAILY_DIGEST view (optional executive rollup, also via COMPLETE)
```

## What's in this repo

| Path | Purpose |
|---|---|
| `sql/01_setup_tables.sql` | Creates the database, warehouse, and tables |
| `sql/02_cortex_triage.sql` | The core Cortex AI logic: classification + summarization |
| `sql/03_daily_digest_view.sql` | Optional: rolls up a day's triage results into an executive summary |
| `sample_data/sample_failures.csv` | Six realistic sample failure logs to demo against |
| `python/run_triage.py` | Loads sample data and runs the SQL pipeline end-to-end via the Snowflake connector |
| `requirements.txt` | Python dependencies |
| `.env.example` | Template for Snowflake connection credentials |

## Running it

**Prerequisites:** a Snowflake account with Cortex AI enabled (available on
standard trial accounts in supported regions) and a role with privileges to
create databases/warehouses.

### Option A — SQL only, via Snowsight

1. Open a Snowsight worksheet and run `sql/01_setup_tables.sql`.
2. Load `sample_data/sample_failures.csv` into `PIPELINE_FAILURES` using
   Snowsight's **Load Data** UI (or `sql/01_setup_tables.sql`'s COPY INTO,
   after staging the file).
3. Run `sql/02_cortex_triage.sql` and review the output.
4. Optionally run `sql/03_daily_digest_view.sql` and `SELECT * FROM
   DAILY_DIGEST;`.

### Option B — end-to-end via Python

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

cp .env.example .env
# edit .env with your Snowflake trial account details

export $(cat .env | xargs)
python python/run_triage.py --load-sample-data
```

## Sample output (illustrative)

| pipeline_name | failure_category | severity | plain_english_summary |
|---|---|---|---|
| labor_stats_bronze_to_silver | null value spike | high severity | The wage_amount field is unexpectedly empty for a large share of records because an upstream system changed how it maps that column, so payroll figures may be missing or wrong. |
| workforce_events_stream | referential integrity break | medium severity | Some workforce events reference employers that haven't loaded yet because the employer dimension table is a step behind, so the join produces orphaned records. |

## Relevance

This directly demonstrates the kind of Cortex AI / GenAI-enabled data
validation and pipeline enhancement called for in modern data engineering
consulting roles — applying LLM functions natively inside Snowflake to
reduce manual root-cause analysis time, on top of an existing dbt +
Airflow + Great Expectations observability stack.
