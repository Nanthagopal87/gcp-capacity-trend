-- 07 · Checks. Run after the first load.

-- (a) Compute Engine usage the rules did NOT classify (last 7 days). Anything capacity-like here
--     means a rule in 01 needs widening. Expected leftovers: network, GPUs, snapshots, images, licences.
SELECT sku.description, usage.unit, ROUND(SUM(usage.amount), 0) AS usage_amount
FROM `${BILLING_TABLE}`
WHERE service.description = 'Compute Engine'
  AND _PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY)
  AND usage.unit IN ('seconds', 'byte-seconds')
  AND NOT REGEXP_CONTAINS(sku.description,
        r'(?i)\bcore\b|vcpu|\bram\b|memory|pd capacity|hyperdisk|local storage|local ssd|snapshot|image|commitment|licen[cs]e|sole tenancy')
GROUP BY 1, 2
ORDER BY usage_amount DESC;

-- (b) Yesterday's org totals. Compare peak vCPU with a live count of RUNNING instances' vCPUs, e.g.
--     the Cloud Asset Inventory console, or `gcloud compute instances list` per project.
--     Expect them close (not identical: the billing figure is an hourly average).
SELECT scope, metric, ROUND(avg_allocated, 1) AS avg_allocated, ROUND(peak_allocated, 1) AS peak_allocated, peak_hour
FROM `${TARGET_DATASET}.capacity_org_daily`
WHERE usage_date = DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY)
ORDER BY metric, scope;

-- (c) Completeness: days with no data (gaps in the export or in loading).
SELECT d AS missing_date
FROM UNNEST(GENERATE_DATE_ARRAY(DATE '${BACKFILL_START}', DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY))) AS d
LEFT JOIN (SELECT DISTINCT usage_date FROM `${TARGET_DATASET}.capacity_org_daily`) t ON t.usage_date = d
WHERE t.usage_date IS NULL
ORDER BY d;
