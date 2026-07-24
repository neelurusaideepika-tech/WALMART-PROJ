-- ============================================================
-- 01_setup_tables.sql
-- Sets up the database objects for the Cortex AI Data Quality
-- Triage Assistant demo.
--
-- Run this in a Snowflake worksheet (or via SnowSQL) with a role
-- that has CREATE DATABASE / WAREHOUSE privileges, e.g. ACCOUNTADMIN
-- or SYSADMIN on a trial account.
-- ============================================================

CREATE DATABASE IF NOT EXISTS DQ_TRIAGE_DEMO;
CREATE SCHEMA IF NOT EXISTS DQ_TRIAGE_DEMO.CORE;

USE DATABASE DQ_TRIAGE_DEMO;
USE SCHEMA CORE;

CREATE WAREHOUSE IF NOT EXISTS DQ_TRIAGE_WH
  WITH WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

USE WAREHOUSE DQ_TRIAGE_WH;

-- Raw failure log table: this stands in for the kind of table you'd
-- populate from dbt test results / Great Expectations checkpoint
-- output / Airflow task logs in a real pipeline-observability setup.
CREATE OR REPLACE TABLE PIPELINE_FAILURES (
    failure_id          NUMBER,
    pipeline_name        STRING,
    check_name           STRING,
    failure_timestamp    TIMESTAMP_NTZ,
    raw_log              STRING
);

-- Table Cortex-generated triage output will land in.
CREATE OR REPLACE TABLE PIPELINE_FAILURE_TRIAGE (
    failure_id           NUMBER,
    pipeline_name         STRING,
    check_name            STRING,
    failure_timestamp     TIMESTAMP_NTZ,
    failure_category      STRING,   -- from CLASSIFY_TEXT
    severity              STRING,   -- from CLASSIFY_TEXT
    plain_english_summary  STRING,   -- from COMPLETE
    suggested_next_step    STRING,   -- from COMPLETE
    triaged_at             TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Load the sample data via Snowsight's "Load Data" UI on
-- sample_data/sample_failures.csv, targeting PIPELINE_FAILURES,
-- OR run the COPY INTO below after staging the file
-- (see 04_load_via_stage.sql for the staged-file version).
