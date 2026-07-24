-- ============================================================
-- 02_cortex_triage.sql
-- The core of the project: uses Snowflake Cortex AI functions to
-- read raw pipeline-failure logs and produce structured triage
-- output, with zero external infrastructure required.
--
-- Cortex functions used:
--   - CLASSIFY_TEXT  -> categorizes each failure and estimates severity
--   - COMPLETE       -> generates a plain-English summary + next step
--
-- Docs: https://docs.snowflake.com/en/user-guide/snowflake-cortex/llm-functions
-- ============================================================

USE DATABASE DQ_TRIAGE_DEMO;
USE SCHEMA CORE;
USE WAREHOUSE DQ_TRIAGE_WH;

-- Step 1: Classify each failure into a category + severity band.
-- CLASSIFY_TEXT takes the text and a list of candidate labels.
CREATE OR REPLACE TEMPORARY TABLE _CLASSIFIED AS
SELECT
    f.failure_id,
    f.pipeline_name,
    f.check_name,
    f.failure_timestamp,
    f.raw_log,
    SNOWFLAKE.CORTEX.CLASSIFY_TEXT(
        f.raw_log,
        ['schema drift', 'null value spike', 'duplicate records',
         'referential integrity break', 'upstream ingestion failure',
         'infrastructure or throttling issue']
    ):label::STRING AS failure_category,
    SNOWFLAKE.CORTEX.CLASSIFY_TEXT(
        f.raw_log,
        ['low severity - self-healing likely', 'medium severity - needs review this week',
         'high severity - blocking downstream reporting, needs immediate attention']
    ):label::STRING AS severity
FROM PIPELINE_FAILURES f;

-- Step 2: Generate a plain-English summary and a suggested next
-- step using COMPLETE, grounded in the classified category so the
-- model doesn't have to re-derive it.
CREATE OR REPLACE TEMPORARY TABLE _SUMMARIZED AS
SELECT
    c.*,
    SNOWFLAKE.CORTEX.COMPLETE(
        'llama3.1-8b',
        CONCAT(
            'You are a data engineering assistant. A pipeline failure was ',
            'classified as category "', c.failure_category, '" with severity "',
            c.severity, '". Here is the raw log:\n\n', c.raw_log,
            '\n\nIn 2-3 plain-English sentences, explain what went wrong and ',
            'why, for a policy analyst with no data engineering background.'
        )
    ) AS plain_english_summary,
    SNOWFLAKE.CORTEX.COMPLETE(
        'llama3.1-8b',
        CONCAT(
            'You are a senior data engineer. Given this pipeline failure log:\n\n',
            c.raw_log,
            '\n\nSuggest ONE concrete, specific next troubleshooting or remediation ',
            'step an on-call data engineer should take right now. Respond in one sentence.'
        )
    ) AS suggested_next_step
FROM _CLASSIFIED c;

-- Step 3: Persist the triage results.
INSERT INTO PIPELINE_FAILURE_TRIAGE
    (failure_id, pipeline_name, check_name, failure_timestamp,
     failure_category, severity, plain_english_summary, suggested_next_step)
SELECT
    failure_id, pipeline_name, check_name, failure_timestamp,
    failure_category, severity, plain_english_summary, suggested_next_step
FROM _SUMMARIZED;

-- Step 4: Review the output.
SELECT
    failure_id,
    pipeline_name,
    check_name,
    failure_category,
    severity,
    plain_english_summary,
    suggested_next_step
FROM PIPELINE_FAILURE_TRIAGE
ORDER BY failure_id;
