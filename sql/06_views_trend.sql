-- 06 · Trend views for dashboards (week / month / year). Run once; they read the tables, not the export.

-- Org-wide trend with true peaks.
--   avg_allocated  = average of the daily averages in the period
--   peak_allocated = highest hourly org total in the period
CREATE OR REPLACE VIEW `${TARGET_DATASET}.v_capacity_trend_org` AS
SELECT
  grain,
  CASE grain
    WHEN 'day'   THEN usage_date
    WHEN 'week'  THEN DATE_TRUNC(usage_date, ISOWEEK)
    WHEN 'month' THEN DATE_TRUNC(usage_date, MONTH)
    WHEN 'year'  THEN DATE_TRUNC(usage_date, YEAR)
  END                       AS period_start,
  scope,
  metric,
  AVG(avg_allocated)        AS avg_allocated,
  MAX(peak_allocated)       AS peak_allocated,
  COUNT(DISTINCT usage_date) AS days_in_period
FROM `${TARGET_DATASET}.capacity_org_daily`,
     UNNEST(['day', 'week', 'month', 'year']) AS grain
GROUP BY grain, period_start, scope, metric;

-- Breakdown trend (BU, environment, workload type, machine family, region, cluster).
-- Averages only: peaks of sub-groups don't add up to a group peak, so they are left out on purpose.
-- The period average divides by the days loaded in that period, so a group that existed for only
-- part of the period is not overstated.
CREATE OR REPLACE VIEW `${TARGET_DATASET}.v_capacity_trend_breakdown` AS
WITH per_day AS (
  SELECT usage_date, metric, bu, environment, workload_type, machine_family, region, gke_cluster,
         SUM(avg_allocated) AS day_avg
  FROM `${TARGET_DATASET}.capacity_daily`
  GROUP BY usage_date, metric, bu, environment, workload_type, machine_family, region, gke_cluster
),
expanded AS (
  SELECT
    g AS grain,
    CASE g
      WHEN 'day'   THEN usage_date
      WHEN 'week'  THEN DATE_TRUNC(usage_date, ISOWEEK)
      WHEN 'month' THEN DATE_TRUNC(usage_date, MONTH)
      WHEN 'year'  THEN DATE_TRUNC(usage_date, YEAR)
    END AS period_start,
    per_day.*
  FROM per_day
  CROSS JOIN UNNEST(['day', 'week', 'month', 'year']) AS g
),
period_days AS (
  SELECT grain, period_start, COUNT(DISTINCT usage_date) AS days_in_period
  FROM expanded
  GROUP BY grain, period_start
)
SELECT
  e.grain, e.period_start, e.metric, e.bu, e.environment, e.workload_type,
  e.machine_family, e.region, e.gke_cluster,
  SUM(e.day_avg) / ANY_VALUE(p.days_in_period) AS avg_allocated,
  ANY_VALUE(p.days_in_period)                  AS days_in_period
FROM expanded AS e
JOIN period_days AS p USING (grain, period_start)
GROUP BY e.grain, e.period_start, e.metric, e.bu, e.environment, e.workload_type,
         e.machine_family, e.region, e.gke_cluster;
