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
  `start_date − EXPORT_LAG_DAYS` to `end_date + LATE_ROW_DAYS` (`_PARTITIONTIME` filter). A daily run
  scans roughly `REPROCESS_DAYS + EXPORT_LAG_DAYS` days of export, twice (capacity and cost); the
  upper bound only matters when loading an older range.
- In the **first 7 days of each month** the window widens to the start of the previous month, so late
  credits and corrections for the closed month are picked up: those runs scan about 5–6 weeks.
- Dry-run before the backfill to see the bytes:
  `bq query --use_legacy_sql=false --dry_run "SELECT * FROM \`<target>.capacity_hourly\`(DATE '2025-01-01', CURRENT_DATE())"`
- Large exports: backfill one month (or quarter) at a time (`CALL load_capacity(DATE '2025-01-01', DATE '2025-01-31')`,
  then the same dates for `load_cost`, …). Each call reads only its own range plus the margins, so
  loading old months one by one costs about the same as one big load.

## Loading a specific range

`04_backfill.sql` loads from `BACKFILL_START` to yesterday. To add or redo any other range (older months
after a first load, or a range after a rule or label-key fix), call the procedures with your dates:

```sql
CALL `<target>.load_capacity`(DATE '2026-10-01', DATE '2026-11-30');
CALL `<target>.load_cost`(DATE '2026-10-01', DATE '2026-11-30');
```

Each call deletes and re-inserts only those days; other days are untouched. Afterwards run check
07 (c) for missing days. After changing a label key or a classification rule, re-render, re-create
`01` and `09`, then reload the affected range.
- Dashboards read the small result tables and views, never the export.

## If your export table is not partitioned on `_PARTITIONTIME`

Billing export tables are normally ingestion-time partitioned. If yours errors on `_PARTITIONTIME`,
replace that filter in `01_fn_capacity_hourly.sql` with one on the column your table is partitioned on
(see the table's **Details** tab), or remove it and accept a full scan per run.

## Upgrading an existing install

When a new version adds a setting (for example `LATE_ROW_DAYS`), copy that line from
`config.example.env` into your `config.env`; the renderer stops with "no value for …" until you do.
Then re-render and re-run the changed files (for `LATE_ROW_DAYS`: `01` and `09`). Tables and loaded data
stay as they are.

