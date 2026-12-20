-- 02 · Result tables (run once).

-- Detail: one row per day and dimension combination.
--   avg_allocated  = average units allocated over the day (hours with nothing running count as 0)
--   peak_allocated = highest hourly value that day *for this row's combination*.
--                    Do not add peaks across rows: use capacity_org_daily for a true org peak.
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
  loaded_at       TIMESTAMP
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
