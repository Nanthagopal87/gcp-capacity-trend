# Scheduling and cost

## Daily refresh

1. Render the files (`render.py`, `render.ps1` or `render.sh`).
2. BigQuery console → **Scheduled queries** → **Create**. Paste `out/05_daily_refresh.sql`.
3. No destination table (the script calls a procedure). Schedule: daily, e.g. 06:00 in your timezone.
4. Run it as a service account with BigQuery Data Viewer on the billing dataset and BigQuery Data
   Editor + Job User on the target dataset.

The procedure deletes and re-inserts the date range inside one transaction, so re-runs and overlaps
are safe.

## Cost control

- The table function and the cost procedure only read export partitions from
  `start_date − EXPORT_LAG_DAYS` (`_PARTITIONTIME` filter). A daily run scans roughly
  `REPROCESS_DAYS + EXPORT_LAG_DAYS` days of export, twice (capacity and cost).
- In the **first 7 days of each month** the window widens to the start of the previous month, so late
  credits and corrections for the closed month are picked up: those runs scan about 5–6 weeks.
- Dry-run before the backfill to see the bytes:
  `bq query --use_legacy_sql=false --dry_run "SELECT * FROM \`<target>.capacity_hourly\`(DATE '2025-01-01', CURRENT_DATE())"`
- Large exports: backfill one month at a time (`CALL load_capacity(DATE '2025-01-01', DATE '2025-01-31')`,
  then the same dates for `load_cost`, …).
- Dashboards read the small result tables and views, never the export.

## If your export table is not partitioned on `_PARTITIONTIME`

Billing export tables are normally ingestion-time partitioned. If yours errors on `_PARTITIONTIME`,
replace that filter in `01_fn_capacity_hourly.sql` with one on the column your table is partitioned on
(see the table's **Details** tab), or remove it and accept a full scan per run.
