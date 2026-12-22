-- 01 · Table function: hourly allocated capacity by dimension, for a usage-date range.
--
-- Method: each billing row covers one usage hour. For vCPU the usage is in core-seconds, for RAM and
-- disks in byte-seconds. Dividing by 3600 gives the average units allocated during that hour
-- (e.g. 4 vCPUs running the whole hour = 14,400 core-seconds / 3600 = 4).
-- "Allocated" therefore means "billed while running": stopped VMs bill no vCPU/RAM; disks bill always.
--
-- Cost: the same rows also carry their charge, so cost and capacity match by construction (used for
-- unit cost). gross_cost = `cost` (after contract pricing, before credits); list_cost = `cost_at_list`;
-- credits = sum of the credits array (negative); net_cost = gross_cost + credits. Commitment fees are
-- separate SKUs and are NOT here: see cost_daily (08-10).
--
-- Reads only export partitions from (start_date - EXPORT_LAG_DAYS) up to (end_date + LATE_ROW_DAYS), so the
-- scan grows with the requested range, not with the age of the range (loading an old month is cheap).

CREATE OR REPLACE TABLE FUNCTION `${TARGET_DATASET}.capacity_hourly`(start_date DATE, end_date DATE) AS
WITH base AS (
  SELECT
    usage_start_time,
    project.id                                                                          AS project_id,
    (SELECT value FROM UNNEST(project.labels) WHERE key = '${BU_LABEL_KEY}'  LIMIT 1)   AS bu,
    (SELECT value FROM UNNEST(project.labels) WHERE key = '${ENV_LABEL_KEY}' LIMIT 1)   AS environment,
    location.region                                                                     AS region,
    COALESCE(
      (SELECT value FROM UNNEST(labels)        WHERE key = '${GKE_CLUSTER_LABEL}' LIMIT 1),
      (SELECT value FROM UNNEST(system_labels) WHERE key = '${GKE_CLUSTER_LABEL}' LIMIT 1)
    )                                                                                   AS gke_cluster,
    sku.description                                                                     AS sku_description,
    usage.unit                                                                          AS usage_unit,
    usage.amount                                                                        AS usage_amount,
    cost                                                                                AS cost,
    cost_at_list                                                                        AS cost_at_list,
    (SELECT IFNULL(SUM(c.amount), 0) FROM UNNEST(credits) AS c)                         AS credit_amount
  FROM `${BILLING_TABLE}`
  WHERE _PARTITIONTIME >= TIMESTAMP(DATE_SUB(start_date, INTERVAL ${EXPORT_LAG_DAYS} DAY))
    AND _PARTITIONTIME <  TIMESTAMP(DATE_ADD(end_date, INTERVAL ${LATE_ROW_DAYS} DAY))
    AND DATE(usage_start_time, '${TIMEZONE}') BETWEEN start_date AND end_date
    AND service.description = 'Compute Engine'
    AND NOT REGEXP_CONTAINS(sku.description, r'(?i)commitment|sole tenancy|licen[cs]e')
),
classified AS (
  SELECT
    *,
    CASE
      WHEN usage_unit = 'seconds'
       AND REGEXP_CONTAINS(sku_description, r'(?i)\bcore\b|vcpu')                      THEN 'vcpu'
      WHEN usage_unit = 'byte-seconds'
       AND REGEXP_CONTAINS(sku_description, r'(?i)\bram\b|memory')
       AND NOT REGEXP_CONTAINS(sku_description, r'(?i)storage|\bpd\b|disk')             THEN 'ram_gib'
      WHEN usage_unit = 'byte-seconds'
       AND REGEXP_CONTAINS(sku_description, r'(?i)pd capacity|hyperdisk.*capacity')
       AND NOT REGEXP_CONTAINS(sku_description, r'(?i)snapshot|image')                  THEN 'disk_gib'
      WHEN usage_unit = 'byte-seconds'
       AND REGEXP_CONTAINS(sku_description, r'(?i)local storage|local ssd')             THEN 'local_ssd_gib'
    END                                                                                 AS metric,
    COALESCE(
      REGEXP_EXTRACT(LOWER(sku_description),
        r'\b(e2|n1|n2d|n2|n4|c2d|c2|c3d|c3|c4a|c4d|c4|t2d|t2a|m1|m2|m3|m4|a2|a3|g2|h3|z3)\b'),
      IF(REGEXP_CONTAINS(sku_description, r'(?i)memory-optimized'),  'm1',
      IF(REGEXP_CONTAINS(sku_description, r'(?i)compute-optimized'), 'c2',
      IF(REGEXP_CONTAINS(sku_description, r'(?i)pd|hyperdisk|local'), 'storage', 'n1/other')))
    )                                                                                   AS machine_family,
    REGEXP_CONTAINS(sku_description, r'(?i)spot|preemptible')                           AS is_spot
  FROM base
)
SELECT
  TIMESTAMP_TRUNC(usage_start_time, HOUR)                     AS usage_hour,
  DATE(usage_start_time, '${TIMEZONE}')                       AS usage_date,
  project_id,
  bu,
  environment,
  region,
  gke_cluster,
  IF(gke_cluster IS NULL, 'VM', 'GKE node')                   AS workload_type,
  machine_family,
  is_spot,
  metric,
  SUM(IF(metric = 'vcpu', usage_amount, usage_amount / POW(1024, 3)) / 3600) AS allocated,
  SUM(cost)                                                   AS gross_cost,
  SUM(cost_at_list)                                           AS list_cost,
  SUM(credit_amount)                                          AS credits,
  SUM(cost + credit_amount)                                   AS net_cost
FROM classified
WHERE metric IS NOT NULL
GROUP BY usage_hour, usage_date, project_id, bu, environment, region, gke_cluster,
         workload_type, machine_family, is_spot, metric;
