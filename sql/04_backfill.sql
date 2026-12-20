-- 04 · One-off backfill from BACKFILL_START to yesterday: capacity (with its cost) and the all-services
-- cost table. Run after 01-03 and 08-09.
-- Cost: two scans of the export from BACKFILL_START. Check the estimate first with a dry run:
--   bq query --use_legacy_sql=false --dry_run "SELECT * FROM \`${TARGET_DATASET}.capacity_hourly\`(DATE '${BACKFILL_START}', CURRENT_DATE())"
-- For very large exports, run it month by month instead (change the two dates and repeat).

CALL `${TARGET_DATASET}.load_capacity`(
  DATE '${BACKFILL_START}',
  DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY)
);

CALL `${TARGET_DATASET}.load_cost`(
  DATE '${BACKFILL_START}',
  DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY)
);
