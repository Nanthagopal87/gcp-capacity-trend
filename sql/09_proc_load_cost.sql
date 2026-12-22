-- 09 · Procedure: (re)load cost_daily for a usage-date range. Safe to re-run (delete + insert in one
-- transaction). Called by the backfill (04) and the daily refresh (05).
-- Reads only export partitions from (start_date - EXPORT_LAG_DAYS) up to (end_date + LATE_ROW_DAYS).

CREATE OR REPLACE PROCEDURE `${TARGET_DATASET}.load_cost`(start_date DATE, end_date DATE)
BEGIN
  BEGIN TRANSACTION;

  DELETE FROM `${TARGET_DATASET}.cost_daily`
  WHERE usage_date BETWEEN start_date AND end_date;

  INSERT INTO `${TARGET_DATASET}.cost_daily`
    (usage_date, invoice_month, project_id, bu, environment, service, region, workload_type,
     gke_cluster, cost_type, is_commitment_fee, fee_metric, currency, gross_cost, list_cost,
     credits_committed_use, credits_sustained_use, credits_discount, credits_promotion,
     credits_other, net_cost, loaded_at)
  WITH src AS (
    SELECT
      DATE(usage_start_time, '${TIMEZONE}')                                               AS usage_date,
      invoice.month                                                                       AS invoice_month,
      project.id                                                                          AS project_id,
      (SELECT value FROM UNNEST(project.labels) WHERE key = '${BU_LABEL_KEY}'  LIMIT 1)   AS bu,
      (SELECT value FROM UNNEST(project.labels) WHERE key = '${ENV_LABEL_KEY}' LIMIT 1)   AS environment,
      service.description                                                                 AS service,
      location.region                                                                     AS region,
      COALESCE(
        (SELECT value FROM UNNEST(labels)        WHERE key = '${GKE_CLUSTER_LABEL}' LIMIT 1),
        (SELECT value FROM UNNEST(system_labels) WHERE key = '${GKE_CLUSTER_LABEL}' LIMIT 1)
      )                                                                                   AS gke_cluster,
      cost_type,
      sku.description                                                                     AS sku_description,
      currency,
      cost,
      cost_at_list,
      (SELECT IFNULL(SUM(c.amount), 0) FROM UNNEST(credits) AS c
        WHERE c.type IN ('COMMITTED_USAGE_DISCOUNT', 'COMMITTED_USAGE_DISCOUNT_DOLLAR_BASE'))  AS cr_cud,
      (SELECT IFNULL(SUM(c.amount), 0) FROM UNNEST(credits) AS c
        WHERE c.type = 'SUSTAINED_USAGE_DISCOUNT')                                        AS cr_sud,
      (SELECT IFNULL(SUM(c.amount), 0) FROM UNNEST(credits) AS c
        WHERE c.type IN ('DISCOUNT', 'SUBSCRIPTION_BENEFIT', 'RESELLER_MARGIN'))           AS cr_discount,
      (SELECT IFNULL(SUM(c.amount), 0) FROM UNNEST(credits) AS c
        WHERE c.type IN ('PROMOTION', 'FREE_TIER'))                                       AS cr_promotion,
      (SELECT IFNULL(SUM(c.amount), 0) FROM UNNEST(credits) AS c
        WHERE c.type IS NULL OR c.type NOT IN (
          'COMMITTED_USAGE_DISCOUNT', 'COMMITTED_USAGE_DISCOUNT_DOLLAR_BASE', 'SUSTAINED_USAGE_DISCOUNT',
          'DISCOUNT', 'SUBSCRIPTION_BENEFIT', 'RESELLER_MARGIN', 'PROMOTION', 'FREE_TIER'))  AS cr_other
    FROM `${BILLING_TABLE}`
    WHERE _PARTITIONTIME >= TIMESTAMP(DATE_SUB(start_date, INTERVAL ${EXPORT_LAG_DAYS} DAY))
      AND _PARTITIONTIME <  TIMESTAMP(DATE_ADD(end_date, INTERVAL ${LATE_ROW_DAYS} DAY))
      AND DATE(usage_start_time, '${TIMEZONE}') BETWEEN start_date AND end_date
  ),
  tagged AS (
    SELECT
      *,
      IF(service = 'Compute Engine', IF(gke_cluster IS NULL, 'VM', 'GKE node'), NULL) AS workload_type,
      -- Resource-based commitment fees name the resource ("Commitment v1: Cpu in ..."); spend-based
      -- fees don't, so their fee_metric stays NULL. Check the wording in 11 (b).
      REGEXP_CONTAINS(sku_description, r'(?i)commitment')                            AS is_commitment_fee,
      CASE
        WHEN NOT REGEXP_CONTAINS(sku_description, r'(?i)commitment')                 THEN NULL
        WHEN REGEXP_CONTAINS(sku_description, r'(?i)\bcpu\b|\bcore\b|vcpu')          THEN 'vcpu'
        WHEN REGEXP_CONTAINS(sku_description, r'(?i)\bram\b|memory')                 THEN 'ram_gib'
      END                                                                            AS fee_metric
    FROM src
  )
  SELECT
    usage_date, invoice_month, project_id, bu, environment, service, region, workload_type,
    gke_cluster, cost_type, is_commitment_fee, fee_metric, currency,
    SUM(cost)                                                      AS gross_cost,
    SUM(cost_at_list)                                              AS list_cost,
    SUM(cr_cud)                                                    AS credits_committed_use,
    SUM(cr_sud)                                                    AS credits_sustained_use,
    SUM(cr_discount)                                               AS credits_discount,
    SUM(cr_promotion)                                              AS credits_promotion,
    SUM(cr_other)                                                  AS credits_other,
    SUM(cost + cr_cud + cr_sud + cr_discount + cr_promotion + cr_other) AS net_cost,
    CURRENT_TIMESTAMP()                                            AS loaded_at
  FROM tagged
  GROUP BY usage_date, invoice_month, project_id, bu, environment, service, region, workload_type,
           gke_cluster, cost_type, is_commitment_fee, fee_metric, currency;

  COMMIT TRANSACTION;
END;
