-- 04 · One-off backfill from BACKFILL_START to yesterday: capacity (with its cost) and the all-services
-- cost table. Run after 01-03 and 08-09.
-- Cost: two scans of the export from BACKFILL_START. Check the estimate first with a dry run:
--   bq query --use_legacy_sql=false --dry_run "SELECT * FROM \`${TARGET_DATASET}.capacity_hourly\`(DATE '${BACKFILL_START}', CURRENT_DATE())"
-- To load a specific range instead (e.g. older months after a first load), call the procedures directly:
--   CALL `${TARGET_DATASET}.load_capacity`(DATE '2026-10-01', DATE '2026-11-30');
--   CALL `${TARGET_DATASET}.load_cost`(DATE '2026-10-01', DATE '2026-11-30');
-- Each call reads only that range's partitions (plus EXPORT_LAG_DAYS before and LATE_ROW_DAYS after),
-- replaces those days and leaves all other days untouched. Large exports: one month or quarter per call.

CALL `${TARGET_DATASET}.load_capacity`(
  DATE '${BACKFILL_START}',
  DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY)
);

CALL `${TARGET_DATASET}.load_cost`(
  DATE '${BACKFILL_START}',
  DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY)
);
