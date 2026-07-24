-- ============================================================
-- 03_daily_digest_view.sql
-- Optional stretch goal: roll up the day's triaged failures into
-- a single executive-readable digest, generated on demand with
-- Cortex COMPLETE. This mirrors the kind of "morning incident
-- digest" a pipeline-observability system would send to a
-- data-platform lead.
-- ============================================================

USE DATABASE DQ_TRIAGE_DEMO;
USE SCHEMA CORE;
USE WAREHOUSE DQ_TRIAGE_WH;

CREATE OR REPLACE VIEW DAILY_DIGEST AS
WITH today AS (
    SELECT
        LISTAGG(
            '- [' || severity || '] ' || pipeline_name || ' (' || check_name || '): '
            || plain_english_summary, '\n'
        ) WITHIN GROUP (ORDER BY failure_timestamp) AS failure_bullets,
        COUNT(*) AS total_failures,
        SUM(CASE WHEN severity ILIKE 'high%' THEN 1 ELSE 0 END) AS high_severity_count
    FROM PIPELINE_FAILURE_TRIAGE
    WHERE failure_timestamp::DATE = CURRENT_DATE()
       OR failure_timestamp::DATE = (SELECT MAX(failure_timestamp::DATE) FROM PIPELINE_FAILURE_TRIAGE)
)
SELECT
    total_failures,
    high_severity_count,
    SNOWFLAKE.CORTEX.COMPLETE(
        'llama3.1-8b',
        CONCAT(
            'You are writing a 3-4 sentence executive summary for a data platform ',
            'leadership standup. Here are today''s pipeline failures:\n\n',
            failure_bullets,
            '\n\nSummarize the overall data quality health, call out anything that ',
            'needs executive attention, and note any pattern across failures.'
        )
    ) AS executive_digest
FROM today;

-- Usage: SELECT * FROM DAILY_DIGEST;
