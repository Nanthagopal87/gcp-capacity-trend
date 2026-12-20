-- 08 · Cost table for the cost trend (run once). All services, not only Compute Engine.
--
-- One row per day and dimension combination, in the billing currency. Every cost column adds up
-- across rows and days. Credits are negative; net_cost = gross_cost + all credits.
-- Commitment fees (committed use discounts) are separate SKUs: flagged here so unit cost can include them.
CREATE TABLE IF NOT EXISTS `${TARGET_DATASET}.cost_daily` (
  usage_date             DATE    NOT NULL,
  invoice_month          STRING,   -- YYYYMM, as on the invoice (late rows can land in the next month)
  project_id             STRING,
  bu                     STRING,
  environment            STRING,
  service                STRING,
  region                 STRING,
  workload_type          STRING,   -- Compute Engine rows only: VM | GKE node; NULL for other services
  gke_cluster            STRING,
  cost_type              STRING,   -- regular | tax | adjustment | rounding_error
  is_commitment_fee      BOOL,
  fee_metric             STRING,   -- vcpu | ram_gib for resource-based commitment fees; else NULL
  currency               STRING,
  gross_cost             FLOAT64,  -- `cost`: after contract pricing, before credits
  list_cost              FLOAT64,  -- `cost_at_list`
  credits_committed_use  FLOAT64,  -- resource- and spend-based committed use discounts
  credits_sustained_use  FLOAT64,
  credits_discount       FLOAT64,  -- contract / subscription discounts, reseller margin
  credits_promotion      FLOAT64,  -- promotions and free tier
  credits_other          FLOAT64,  -- any credit type not listed above (see 11 (a))
  net_cost               FLOAT64,
  loaded_at              TIMESTAMP
)
PARTITION BY usage_date
CLUSTER BY service, bu, environment, cost_type
OPTIONS (description = 'Daily cost by dimension, all services (gcp-capacity-trend)');
