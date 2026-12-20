-- 03 · Procedure: (re)load both tables for a usage-date range. Safe to re-run (delete + insert in one
-- transaction). Used by the daily scheduled query (05) and the one-off backfill (04).

CREATE OR REPLACE PROCEDURE `${TARGET_DATASET}.load_capacity`(start_date DATE, end_date DATE)
BEGIN
  CREATE OR REPLACE TEMP TABLE hourly AS
  SELECT * FROM `${TARGET_DATASET}.capacity_hourly`(start_date, end_date);

  BEGIN TRANSACTION;

  DELETE FROM `${TARGET_DATASET}.capacity_daily`
  WHERE usage_date BETWEEN start_date AND end_date;

  INSERT INTO `${TARGET_DATASET}.capacity_daily`
    (usage_date, project_id, bu, environment, region, gke_cluster, workload_type, machine_family,
     is_spot, metric, avg_allocated, peak_allocated, loaded_at, gross_cost, list_cost, credits, net_cost)
  SELECT
    usage_date, project_id, bu, environment, region, gke_cluster, workload_type,
    machine_family, is_spot, metric,
    SUM(allocated) / 24      AS avg_allocated,
    MAX(allocated)           AS peak_allocated,
    CURRENT_TIMESTAMP()      AS loaded_at,
    SUM(gross_cost)          AS gross_cost,
    SUM(list_cost)           AS list_cost,
    SUM(credits)             AS credits,
    SUM(net_cost)            AS net_cost
  FROM hourly
  GROUP BY usage_date, project_id, bu, environment, region, gke_cluster, workload_type,
           machine_family, is_spot, metric;

  DELETE FROM `${TARGET_DATASET}.capacity_org_daily`
  WHERE usage_date BETWEEN start_date AND end_date;

  INSERT INTO `${TARGET_DATASET}.capacity_org_daily`
    (usage_date, scope, metric, avg_allocated, peak_allocated, peak_hour, loaded_at)
  WITH per_hour AS (
    SELECT usage_date, usage_hour, scope, metric, SUM(allocated) AS hour_total
    FROM hourly, UNNEST(['all', workload_type]) AS scope
    GROUP BY usage_date, usage_hour, scope, metric
  )
  SELECT
    usage_date, scope, metric,
    SUM(hour_total) / 24                                     AS avg_allocated,
    MAX(hour_total)                                          AS peak_allocated,
    ARRAY_AGG(usage_hour ORDER BY hour_total DESC, usage_hour LIMIT 1)[OFFSET(0)] AS peak_hour,
    CURRENT_TIMESTAMP()                                      AS loaded_at
  FROM per_hour
  GROUP BY usage_date, scope, metric;

  COMMIT TRANSACTION;
END;
