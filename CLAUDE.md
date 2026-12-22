# CLAUDE.md

Guidance for Claude Code (and other AI assistants) working in this repository. Human docs: [README.md](README.md).

## What this is

A **public, generic** BigQuery toolkit: org-wide Compute Engine + GKE node capacity (vCPU, RAM, disk),
cost (all services) and unit cost as a daily → yearly trend, rebuilt from the Cloud Billing **detailed** export. SQL lives in `sql/` with
`${PLACEHOLDERS}`; `render.py` / `render.ps1` / `render.sh` fill them from `config.env` into `out/`.
Users copy the rendered SQL into their own BigQuery project. There is no application code and no
dependency beyond the Python standard library.

## Hard rules

1. **Placeholders only. Never commit real values.** No real project IDs, dataset names, billing
   account IDs, label values, SKU lists, numbers, IPs, emails or organisation names in any tracked
   file. `config.env`, `out/` and `*.local.*` are git-ignored: keep it that way.
2. **Generic wording.** Docs and comments describe "an organisation" / "your export". Never name or
   hint at any employer, customer or internal system. Example data must be invented and labelled so (the dashboard preview keeps its "Illustrative data" banner).
3. **Don't claim validation that hasn't happened.** The SQL is written against the documented export
   schema; it has not yet been run on a real export. Say "validated" only after a real run (step 00
   + checks in 07), and record it in the README.
4. **One commit author, no AI trailer.** Commits are authored by the repo owner; do **not** add
   `Co-Authored-By` lines for AI assistants.
5. **Ask before pushing.** This repo is public: a push publishes. Commit locally; push only on the
   owner's explicit OK.

## Layout

| Path | Purpose |
|---|---|
| `sql/00_discover_skus.sql` | Lists Compute Engine SKUs/units and how the rules classify them |
| `sql/01_fn_capacity_hourly.sql` | Table function `capacity_hourly(start, end)`: the classification rules live here |
| `sql/02_tables.sql` | `capacity_daily` (detail) and `capacity_org_daily` (org totals, true peaks) |
| `sql/03_proc_load_capacity.sql` | Procedure `load_capacity(start, end)`: delete + insert in one transaction |
| `sql/04_backfill.sql`, `05_daily_refresh.sql` | CALLs of the procedure (one-off, scheduled) |
| `sql/06_views_trend.sql` | `v_capacity_trend_org` (avg + true peak), `v_capacity_trend_breakdown` (avg only) |
| `sql/07_checks.sql` | Unclassified usage, reconciliation, missing days |
| `sql/08_cost_tables.sql` | `cost_daily` (all services; gross, list, credits by type, net) |
| `sql/09_proc_load_cost.sql` | Procedure `load_cost(start, end)`: delete + insert in one transaction |
| `sql/10_views_cost.sql` | `v_cost_trend`, `v_cost_invoice_month`, `v_unit_cost` |
| `sql/11_cost_checks.sql` | Credit types, commitment-fee SKUs, invoice match, unit-cost sanity |
| `ROADMAP.md` | Proposed next steps (phases 1–4); update it when an item ships |
| `config.example.env` | Every placeholder with a documented default or `<...>` marker |
| `render.py`, `render.ps1`, `render.sh` | Three equivalent renderers (Windows, PowerShell-only laptops, bash/Cloud Shell) |
| `tests/test_render.py` | Standard-library tests for the renderers |
| `tests/test_sql_static.py` | Static SQL checks: every used object is created, export reads are partition-filtered |
| `docs/` | `architecture.md` (ADD: system design, data model, ADRs; keep it in step with SQL changes), `method.md` (why ÷ 3600, peaks), `scheduling.md` (cost, schedule), `looker-studio.md` |
| `examples/dashboard-preview.html` | Self-contained mock-up of the Looker Studio report, capacity and cost sections (generated data, no external scripts, no currency shown); screenshots `dashboard-preview-*.jpg` |

## Design invariants (keep these true when changing SQL)

- **Allocation = usage ÷ 3600 per usage hour** (core-seconds → vCPU; byte-seconds → GiB with `/ POW(1024, 3)`).
  Daily average = sum of hourly values ÷ 24; daily peak = max hourly value.
- **Peaks are not additive.** Org peaks come from the org-wide hourly total (`capacity_org_daily`);
  the breakdown view exposes averages only. Don't add a "peak" to breakdowns by summing.
- **Scan control:** everything that reads the export goes through `capacity_hourly(start, end)` or
  `load_cost(start, end)`, both filtering `_PARTITIONTIME` between `start - EXPORT_LAG_DAYS` and
  `end + LATE_ROW_DAYS` (a test enforces both bounds, so old ranges stay cheap). Never add a
  query that scans the whole export without a partition filter (00, 07 and 11 limit to a few days or
  one invoice month; a test enforces that every export read mentions `_PARTITIONTIME`).
- **Costs add up; peaks don't.** Cost columns are sums everywhere. Unit cost is always SUM(cost) ÷
  SUM(unit-hours), never an average of ratios. Net cost = `cost` + sum of all credits.
- **Capacity cost and capacity come from the same rows** (`capacity_hourly`), so unit cost needs no
  join on SKUs. Commitment fees are separate SKUs, taken from `cost_daily` and allocated org-wide only.
- **Inserts name their columns** (tables may gain columns via `ALTER TABLE … ADD COLUMN IF NOT EXISTS`).
- **Refresh window:** last `REPROCESS_DAYS` days, widened to the start of the previous month during
  the first 7 days of a month (late credits). Both procedures use the same window.
- **Idempotent loads:** the procedure deletes then inserts the date range inside one transaction.
- **Days are cut in `${TIMEZONE}`** (`DATE(usage_start_time, '${TIMEZONE}')`) consistently everywhere.
- **Classification rules are duplicated on purpose** in `00` (preview column), `01` (the real rules)
  and `07 (a)` (inverse filter). Change all three together. The commitment-fee rule lives in `09` and
  is repeated in `11 (b)`.
- Every file in `sql/` must run on its own after rendering (no cross-file variables).

## Adding or changing a placeholder

1. Use `${UPPER_SNAKE}` in the SQL.
2. Add it to `config.example.env` with a comment and a safe default (or a `<...>` marker if it must be filled).
3. Mention it in README "Quick start" if users must change it.
4. Run the tests (they fail if a placeholder is missing from the example config).

## Checks before every commit

```bash
python -m unittest discover -s tests -v     # renderers: no leftovers, LF only, three renderers identical
git status --short                          # config.env / out/ must not appear
git grep -nI -E '@[a-z0-9-]+\.(com|in|org)|[0-9]{1,3}(\.[0-9]{1,3}){3}' -- . ':!LICENSE'   # expect nothing
```

There is no BigQuery in CI. If you change SQL, also dry-run it against a real export when one is
available: render, then `bq query --use_legacy_sql=false --dry_run < out/<file>.sql`.

## Conventions

- BigQuery Standard SQL; uppercase keywords; one clause per line for anything non-trivial; comments
  explain *why*, not what.
- Files are **UTF-8, LF line endings** (`.gitattributes`; `render.ps1` is CRLF). On Windows, write
  files with `newline="\n"` in Python.
- Keep docs short and in plain English; update `README.md` and `docs/method.md` when behaviour changes.
- Commit messages: imperative summary line, short bullet body.
