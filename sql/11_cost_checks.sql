-- 11 · Cost checks. (a) and (b) can run before loading; (c) and (d) after the backfill.

-- (a) Cost types and credit types in your export (last 7 days). Any credit type not in the list in
--     09 lands in credits_other: add it to the right bucket if it matters to you.
SELECT
  t.cost_type,
  c.type                               AS credit_type,
  COUNT(*)                             AS row_count,
  ROUND(SUM(c.amount), 2)              AS credit_amount
FROM `${BILLING_TABLE}` AS t
LEFT JOIN UNNEST(t.credits) AS c
WHERE t._PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY)
GROUP BY 1, 2
ORDER BY 1, 2;

-- (b) Commitment fee SKUs (last 35 days) and the metric each is allocated to. NULL fee_metric =
--     not allocated to a unit cost (typical for spend-based commitments): decide your own rule if large.
SELECT
  service.description                  AS service,
  sku.description                      AS sku_description,
  CASE
    WHEN REGEXP_CONTAINS(sku.description, r'(?i)\bcpu\b|\bcore\b|vcpu') THEN 'vcpu'
    WHEN REGEXP_CONTAINS(sku.description, r'(?i)\bram\b|memory')        THEN 'ram_gib'
  END                                  AS fee_metric,
  ROUND(SUM(cost), 2)                  AS gross_cost
FROM `${BILLING_TABLE}`
WHERE _PARTITIONTIME >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 35 DAY)
  AND REGEXP_CONTAINS(sku.description, r'(?i)commitment')
GROUP BY 1, 2, 3
ORDER BY gross_cost DESC;

-- (c) Invoice match for the last complete invoice month: export vs cost_daily. Expect a difference
--     near zero once the month is final (about a week into the next month), if the backfill covers
--     the month before it too (late rows). Then compare net_cost with the invoice itself.
WITH m AS (
  SELECT FORMAT_DATE('%Y%m', DATE_SUB(DATE_TRUNC(CURRENT_DATE('${TIMEZONE}'), MONTH), INTERVAL 1 MONTH)) AS month,
         DATE_SUB(DATE_TRUNC(CURRENT_DATE('${TIMEZONE}'), MONTH), INTERVAL 1 MONTH)                     AS first_day
),
export_side AS (
  SELECT t.cost_type,
         SUM(t.cost) + SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(t.credits) AS c), 0)) AS net_cost
  FROM `${BILLING_TABLE}` AS t, m
  WHERE t._PARTITIONTIME >= TIMESTAMP(DATE_SUB(m.first_day, INTERVAL ${EXPORT_LAG_DAYS} DAY))
    AND t.invoice.month = m.month
  GROUP BY t.cost_type
),
loaded_side AS (
  SELECT cost_type, SUM(net_cost) AS net_cost
  FROM `${TARGET_DATASET}.cost_daily`, m
  WHERE invoice_month = m.month
  GROUP BY cost_type
)
SELECT
  cost_type,
  ROUND(e.net_cost, 2)                         AS export_net_cost,
  ROUND(l.net_cost, 2)                         AS loaded_net_cost,
  ROUND(IFNULL(e.net_cost, 0) - IFNULL(l.net_cost, 0), 2) AS difference
FROM export_side AS e
FULL JOIN loaded_side AS l USING (cost_type)
ORDER BY cost_type;

-- (d) Unit cost, last complete month, org-wide. Sanity-check cost_per_unit_hour for vcpu against the
--     public on-demand price of your main machine family: with discounts it should be at or below it.
SELECT
  metric,
  ROUND(unit_hours, 0)            AS unit_hours,
  ROUND(cost_per_unit_hour, 4)    AS cost_per_unit_hour,
  ROUND(cost_per_unit_month, 2)   AS cost_per_unit_month,
  ROUND(list_per_unit_hour, 4)    AS list_per_unit_hour,
  ROUND(discount_vs_list * 100, 1) AS discount_vs_list_pct
FROM `${TARGET_DATASET}.v_unit_cost`
WHERE grain = 'month'
  AND scope = 'all'
  AND period_start = DATE_SUB(DATE_TRUNC(CURRENT_DATE('${TIMEZONE}'), MONTH), INTERVAL 1 MONTH)
ORDER BY metric;
