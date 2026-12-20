-- 05 · Daily refresh: paste as a BigQuery scheduled query (no destination table; it calls the procedure).
-- Re-processes the last REPROCESS_DAYS complete days, because billing rows arrive late and are corrected.
-- Schedule it after the export settles, e.g. daily at 06:00 in your timezone.

CALL `${TARGET_DATASET}.load_capacity`(
  DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL ${REPROCESS_DAYS} DAY),
  DATE_SUB(CURRENT_DATE('${TIMEZONE}'), INTERVAL 1 DAY)
);
