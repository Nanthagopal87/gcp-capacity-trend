-- 02 · Result tables (run once).

-- Detail: one row per day and dimension combination.
--   avg_allocated  = average units allocated over the day (hours with nothing running count as 0)
--   peak_allocated = highest hourly value that day *for this row's combination*.
--                    Do not add peaks across rows: use capacity_org_daily for a true org peak.
--   gross_cost / list_cost / credits / net_cost = the day's charge for these rows, in the billing
--                    currency. Costs DO add up across rows (unlike peaks).
CREATE TABLE IF NOT EXISTS `${TARGET_DATASET}.capacity_daily` (
  usage_date      DATE      NOT NULL,
  project_id      STRING,
  bu              STRING,
  environment     STRING,
  region          STRING,
  gke_cluster     STRING,
  workload_type   STRING,   -- VM | GKE node
  machine_family  STRING,
  is_spot         BOOL,
  metric          STRING    NOT NULL,   -- vcpu | ram_gib | disk_gib | local_ssd_gib
  avg_allocated   FLOAT64,
  peak_allocated  FLOAT64,
  loaded_at       TIMESTAMP,
  gross_cost      FLOAT64,   -- `cost`: after contract pricing, before credits
  list_cost       FLOAT64,   -- `cost_at_list`
  credits         FLOAT64,   -- sum of credits (negative)
  net_cost        FLOAT64    -- gross_cost + credits
)
PARTITION BY usage_date
CLUSTER BY metric, bu, environment, workload_type
OPTIONS (description = 'Daily allocated Compute Engine / GKE node capacity by dimension (gcp-capacity-trend)');

-- Org totals with true peaks (peak of the org-wide hourly sum), overall and per workload type.
CREATE TABLE IF NOT EXISTS `${TARGET_DATASET}.capacity_org_daily` (
  usage_date      DATE      NOT NULL,
  scope           STRING    NOT NULL,   -- 'all' | 'VM' | 'GKE node'
  metric          STRING    NOT NULL,
  avg_allocated   FLOAT64,
  peak_allocated  FLOAT64,
  peak_hour       TIMESTAMP,            -- first hour at which the peak occurred
  loaded_at       TIMESTAMP
)
PARTITION BY usage_date
CLUSTER BY metric, scope
OPTIONS (description = 'Daily org-wide allocated capacity with true hourly peaks (gcp-capacity-trend)');

-- Upgrade: tables created before the cost columns existed get them here (no-op otherwise).
ALTER TABLE `${TARGET_DATASET}.capacity_daily`
  ADD COLUMN IF NOT EXISTS gross_cost FLOAT64,
  ADD COLUMN IF NOT EXISTS list_cost  FLOAT64,
  ADD COLUMN IF NOT EXISTS credits    FLOAT64,
  ADD COLUMN IF NOT EXISTS net_cost   FLOAT64;
