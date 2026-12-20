-- 10 · Cost views for dashboards (run once). They read the result tables, not the export.

-- Cost trend: period totals by dimension. Costs add up, so any breakdown can be summed safely.
-- Most reports filter cost_type = 'regular' (tax and adjustments are not tied to resources).
CREATE OR REPLACE VIEW `${TARGET_DATASET}.v_cost_trend` AS
SELECT
  grain,
  CASE grain
    WHEN 'day'   THEN usage_date
    WHEN 'week'  THEN DATE_TRUNC(usage_date, ISOWEEK)
    WHEN 'month' THEN DATE_TRUNC(usage_date, MONTH)
    WHEN 'year'  THEN DATE_TRUNC(usage_date, YEAR)
  END                              AS period_start,
  bu, environment, service, region, workload_type, gke_cluster,
  cost_type, is_commitment_fee, currency,
  SUM(gross_cost)                  AS gross_cost,
  SUM(list_cost)                   AS list_cost,
  SUM(credits_committed_use)       AS credits_committed_use,
  SUM(credits_sustained_use)       AS credits_sustained_use,
  SUM(credits_discount)            AS credits_discount,
  SUM(credits_promotion)           AS credits_promotion,
  SUM(credits_other)               AS credits_other,
  SUM(net_cost)                    AS net_cost
FROM `${TARGET_DATASET}.cost_daily`,
     UNNEST(['day', 'week', 'month', 'year']) AS grain
GROUP BY grain, period_start, bu, environment, service, region, workload_type, gke_cluster,
         cost_type, is_commitment_fee, currency;

-- Invoice view: totals by invoice month, for matching the invoice (all cost types included).
CREATE OR REPLACE VIEW `${TARGET_DATASET}.v_cost_invoice_month` AS
SELECT
  invoice_month, cost_type, currency,
  SUM(gross_cost)                  AS gross_cost,
  SUM(net_cost - gross_cost)       AS credits,
  SUM(net_cost)                    AS net_cost
FROM `${TARGET_DATASET}.cost_daily`
GROUP BY invoice_month, cost_type, currency;

-- Unit cost: what one vCPU-hour, or one GiB of RAM / disk, costs per period, org-wide and VM vs GKE node.
--   unit_hours            = vCPU-hours or GiB-hours allocated in the period (from capacity_daily)
--   resource_net_cost     = net cost of exactly those rows (same classification, so it matches)
--   commitment_fees       = resource-based commitment fees for that metric; scope 'all' only, because
--                           a fee can't be split between VMs and GKE nodes without a rule of your own
--   cost_per_unit_hour    = (resource_net_cost + commitment_fees) / unit_hours
--   cost_per_unit_month   = cost_per_unit_hour × 730 (Google's hours per month)
--   discount_vs_list      = 1 − effective cost / list cost
CREATE OR REPLACE VIEW `${TARGET_DATASET}.v_unit_cost` AS
WITH cap AS (
  SELECT usage_date, scope, metric,
         SUM(avg_allocated) * 24  AS unit_hours,
         SUM(net_cost)            AS resource_net_cost,
         SUM(list_cost)           AS list_cost
  FROM `${TARGET_DATASET}.capacity_daily`, UNNEST(['all', workload_type]) AS scope
  GROUP BY usage_date, scope, metric
),
fees AS (
  SELECT usage_date, 'all' AS scope, fee_metric AS metric, SUM(net_cost) AS commitment_fees
  FROM `${TARGET_DATASET}.cost_daily`
  WHERE is_commitment_fee AND fee_metric IS NOT NULL
  GROUP BY usage_date, fee_metric
),
daily AS (
  SELECT cap.*, IFNULL(fees.commitment_fees, 0) AS commitment_fees
  FROM cap
  LEFT JOIN fees USING (usage_date, scope, metric)
)
SELECT
  grain,
  CASE grain
    WHEN 'day'   THEN usage_date
    WHEN 'week'  THEN DATE_TRUNC(usage_date, ISOWEEK)
    WHEN 'month' THEN DATE_TRUNC(usage_date, MONTH)
    WHEN 'year'  THEN DATE_TRUNC(usage_date, YEAR)
  END                                                                          AS period_start,
  scope,
  metric,
  SUM(unit_hours)                                                              AS unit_hours,
  SUM(resource_net_cost)                                                       AS resource_net_cost,
  SUM(commitment_fees)                                                         AS commitment_fees,
  SUM(list_cost)                                                               AS list_cost,
  SAFE_DIVIDE(SUM(resource_net_cost) + SUM(commitment_fees), SUM(unit_hours))       AS cost_per_unit_hour,
  SAFE_DIVIDE(SUM(resource_net_cost) + SUM(commitment_fees), SUM(unit_hours)) * 730 AS cost_per_unit_month,
  SAFE_DIVIDE(SUM(list_cost), SUM(unit_hours))                                 AS list_per_unit_hour,
  1 - SAFE_DIVIDE(SUM(resource_net_cost) + SUM(commitment_fees), SUM(list_cost)) AS discount_vs_list,
  scope = 'all'                                                                AS includes_commitment_fees
FROM daily,
     UNNEST(['day', 'week', 'month', 'year']) AS grain
GROUP BY grain, period_start, scope, metric;
