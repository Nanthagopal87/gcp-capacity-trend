-- 00 · Discover which Compute Engine SKUs and usage units appear in your export (last 7 days).
-- Run this first. Check that the vCPU / RAM / disk rules in 01 classify every row you care about
-- (column `would_classify_as`). Rows with NULL there are ignored by the toolkit.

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
