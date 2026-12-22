"""Static checks on sql/ (no BigQuery needed). Run: python -m unittest discover -s tests -v

- Every `${TARGET_DATASET}.<object>` that is used is also created by some file.
- Every file that reads the billing export limits the scan with a _PARTITIONTIME filter.
- The core functions, tables, procedures and views all exist.
"""
import re
import unittest
from pathlib import Path

SQL = Path(__file__).resolve().parents[1] / "sql"
FILES = {p.name: p.read_text(encoding="utf-8") for p in sorted(SQL.glob("*.sql"))}
OBJ = re.compile(r"`\$\{TARGET_DATASET\}\.([a-z_]+)`")
CREATED = re.compile(r"CREATE\s+(?:OR\s+REPLACE\s+)?(?:TABLE\s+FUNCTION|TABLE|VIEW|PROCEDURE)"
                     r"(?:\s+IF\s+NOT\s+EXISTS)?\s+`\$\{TARGET_DATASET\}\.([a-z_]+)`", re.I)


class SqlStaticTest(unittest.TestCase):
    def test_every_used_object_is_created(self):
        created = set()
        used = {}
        for name, text in FILES.items():
            created |= set(CREATED.findall(text))
            for obj in OBJ.findall(text):
                used.setdefault(obj, set()).add(name)
        missing = {o: sorted(f) for o, f in used.items() if o not in created}
        self.assertEqual(missing, {}, "objects used but never created")

    def test_export_reads_are_partition_filtered(self):
        for name, text in FILES.items():
            if "${BILLING_TABLE}" in text:
                self.assertIn("_PARTITIONTIME", text, f"{name} reads the export without a partition filter")

    def test_loaders_bound_the_scan_on_both_sides(self):
        # Loading an old range must not scan every partition up to today.
        for name in ("01_fn_capacity_hourly.sql", "09_proc_load_cost.sql"):
            text = FILES[name]
            self.assertIn("_PARTITIONTIME >= TIMESTAMP(DATE_SUB(start_date", text, f"{name}: no lower bound")
            self.assertIn("_PARTITIONTIME <  TIMESTAMP(DATE_ADD(end_date, INTERVAL ${LATE_ROW_DAYS} DAY))",
                          text, f"{name}: no upper bound")

    def test_core_objects_exist(self):
        joined = "\n".join(FILES.values())
        for obj in ("capacity_hourly", "capacity_daily", "capacity_org_daily", "load_capacity",
                    "cost_daily", "load_cost", "v_cost_trend", "v_cost_invoice_month", "v_unit_cost"):
            self.assertRegex(joined, rf"CREATE[^`]*`\$\{{TARGET_DATASET\}}\.{obj}`", obj)


if __name__ == "__main__":
    unittest.main()
