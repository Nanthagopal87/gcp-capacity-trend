-- 00 · Discover your export before loading anything (last 7 days of partitions). Run this first.
-- (a) Compute Engine SKUs and units: check that the vCPU / RAM / disk rules in 01 classify every row
--     you care about (column `would_classify_as`). Rows with NULL there are ignored by the toolkit.
-- (b) Project label keys: set BU_LABEL_KEY / ENV_LABEL_KEY in config.env to the keys you actually use
--     (`used_by_config` = true for the keys currently configured).
-- (c) GKE cluster label: confirms GKE_CLUSTER_LABEL is found on Compute Engine rows.

-- (a) SKUs and how the rules classify them

SELECT
  sku.description                                   AS sku_description,
  usage.unit                                        AS usage_unit,
  CASE
    WHEN REGEXP_CONTAINS(sku.description, r'(?i)commitment|sole tenancy|licen[cs]e') THEN NULL
    WHEN usage.unit = 'seconds'
     AND REGEXP_CONTAINS(sku.description, r'(?i)\bcore\b|vcpu')                     THEN 'vcpu'
    WHEN usage.unit = 'byte-seconds'
     AND REGEXP_CONTAINS(sku.description, r'(?i)\bram\b|memory')
     AND NOT REGEXP_CONTAINS(sku.description, r'(?i)storage|\bpd\b|disk')            THEN 'ram_gib'
    WHEN usage.unit = 'byte-seconds'
     AND REGEXP_CONTAINS(sku.description, r'(?i)pd capacity|hyperdisk.*capacity')
     AND NOT REGEXP_CONTAINS(sku.description, r'(?i)snapshot|image')                 THEN 'disk_gib'
    WHEN usage.unit = 'byte-seconds'
     AND REGEXP_CONTAINS(sku.description, r'(?i)local storage|local ssd')            THEN 'local_ssd_gib'
  END                                               AS would_classify_as,
  COUNT(*)                                          AS row_count,
  ROUND(SUM(usage.amount), 0)                       AS usage_amount
FROM `${BILLING_TABLE}`
WHERE service.description = 'Compute Engine'
  AND _PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY)
GROUP BY 1, 2, 3
ORDER BY would_classify_as IS NULL, usage_unit, usage_amount DESC;

-- (b) Project label keys
SELECT
  l.key                                                          AS project_label_key,
  COUNT(DISTINCT project.id)                                     AS projects,
  ARRAY_TO_STRING(ARRAY_AGG(DISTINCT l.value IGNORE NULLS LIMIT 5), ', ') AS sample_values,
  l.key IN ('${BU_LABEL_KEY}', '${ENV_LABEL_KEY}')               AS used_by_config
FROM `${BILLING_TABLE}`, UNNEST(project.labels) AS l
WHERE _PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY)
GROUP BY l.key
ORDER BY projects DESC;

-- (c) GKE cluster label on Compute Engine rows (resource labels or system labels)
SELECT
  COUNTIF(EXISTS(SELECT 1 FROM UNNEST(labels)        WHERE key = '${GKE_CLUSTER_LABEL}')) AS rows_with_resource_label,
  COUNTIF(EXISTS(SELECT 1 FROM UNNEST(system_labels) WHERE key = '${GKE_CLUSTER_LABEL}')) AS rows_with_system_label,
  COUNT(*)                                                                                 AS compute_engine_rows
FROM `${BILLING_TABLE}`
WHERE service.description = 'Compute Engine'
  AND _PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY);
