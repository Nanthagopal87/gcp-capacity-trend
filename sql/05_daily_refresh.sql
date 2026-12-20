-- 05 · Daily refresh: paste as a BigQuery scheduled query (no destination table; it calls the procedures).
-- Re-processes the last REPROCESS_DAYS complete days, because billing rows arrive late and are corrected.
-- In the first 7 days of a month it reloads from the start of the previous month instead: credits and
-- corrections for a closed month keep arriving until the invoice is final (early in the next month).
-- Schedule it after the export settles, e.g. daily at 06:00 in your timezone.

DECLARE today      DATE DEFAULT CURRENT_DATE('${TIMEZONE}');
DECLARE start_date DATE DEFAULT IF(
  EXTRACT(DAY FROM today) <= 7,
  DATE_TRUNC(DATE_SUB(today, INTERVAL 1 MONTH), MONTH),
  DATE_SUB(today, INTERVAL ${REPROCESS_DAYS} DAY)
);
DECLARE end_date   DATE DEFAULT DATE_SUB(today, INTERVAL 1 DAY);

CALL `${TARGET_DATASET}.load_capacity`(start_date, end_date);
CALL `${TARGET_DATASET}.load_cost`(start_date, end_date);
