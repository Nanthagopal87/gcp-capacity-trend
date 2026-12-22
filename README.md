# gcp-capacity-trend

**Org-wide Compute Engine and GKE node capacity (vCPU, RAM, disk), its cost, and the unit cost per
vCPU-hour and GiB as a daily → yearly trend, built from the Cloud Billing detailed export in BigQuery.**
No agents, no Asset Inventory snapshots, and history goes back as far as your billing export does.

Answers the capacity-planning questions platform teams get asked:

- How many vCPUs / GiB of RAM / GiB of disk do we run across the organisation, and how is it growing?
- What is the **average** and what is the **peak** (busiest hour) per day, week, month, year?
- How does it split by business unit, environment, region, machine family, **plain VMs vs GKE nodes**, spot vs on-demand?
- What does it **cost** per day / month / year, by service, business unit and environment, before and after credits?
- What is the **unit cost**: one vCPU-hour, one GiB-month of RAM or disk? Is it falling as usage grows, and how far below list price are we?

## What the report looks like

![Dashboard preview: headline figures and the org-wide average vs peak trend](examples/dashboard-preview-top.jpg)
![Dashboard preview: VMs vs GKE nodes, business units, machine-family mix, top clusters](examples/dashboard-preview-bottom.jpg)
![Dashboard preview: cost by service, unit cost vs list price, savings from credits](examples/dashboard-preview-cost.jpg)

*Illustrative data (an invented organisation).* Download and open
[examples/dashboard-preview.html](examples/dashboard-preview.html) for the interactive version: grain,
metric, business-unit and environment filters, hover read-outs, table view per chart, dark mode, and a
cost section (cost by service, unit cost vs list price, savings from credits). It is a
self-contained mock-up of the Looker Studio report described in [docs/looker-studio.md](docs/looker-studio.md).

## How it works (one paragraph)

The detailed billing export has one row per resource, SKU and usage hour. For vCPUs the usage is
**core-seconds**; for RAM and disks it is **byte-seconds**. Divide by 3600 and you get the average units
allocated in that hour (4 vCPUs running a full hour = 14,400 core-seconds ÷ 3600 = 4). Sum the hours of a
day ÷ 24 → **daily average**; take the busiest hour → **daily peak**. GKE Standard nodes are Compute
Engine VMs carrying the `goog-k8s-cluster-name` label, so the same data splits VMs from GKE nodes.
The same rows also carry their charge (`cost`, `cost_at_list`, `credits`), so **cost and capacity match
by construction**: unit cost = net cost of those rows (plus commitment fees) ÷ vCPU-hours or GiB-hours.
Details and caveats: [docs/method.md](docs/method.md).

## What you need

- Cloud Billing export to BigQuery with the **detailed usage cost** (resource-level) table enabled.
- A dataset you can create functions, procedures, tables and views in.
- Roles: BigQuery Data Viewer on the billing dataset, BigQuery Data Editor + Job User on the target.

## Quick start

```bash
cp config.example.env config.env      # fill in your table, dataset, timezone, label keys
python render.py                       # or: .\render.ps1  (Windows)  or: ./render.sh  (bash)
```

`render` writes ready-to-run files into `out/` (git-ignored). No Python or shell at hand? Open a file in
`sql/` and find-and-replace each `${NAME}` with the value from your config: every file stands alone.

Then run, in the BigQuery console or with `bq query --use_legacy_sql=false < out/<file>`:

| Step | File | Run | What it does |
|---|---|---|---|
| 0 | `00_discover_skus.sql` | first, once | Lists Compute Engine SKUs and how the rules classify them, the project label keys in use, and whether the GKE cluster label is found |
| 1 | `01_fn_capacity_hourly.sql` | once | Table function `capacity_hourly(start, end)`: hourly allocation by dimension |
| 2 | `02_tables.sql` | once | Tables `capacity_daily` (detail) and `capacity_org_daily` (org totals, true peaks) |
| 3 | `03_proc_load_capacity.sql` | once | Procedure `load_capacity(start, end)`: idempotent delete + insert |
| 4 | `04_backfill.sql` | once | Loads history from `BACKFILL_START`; any other range: call the procedures with your dates ([scheduling](docs/scheduling.md#loading-a-specific-range)) |
| 5 | `05_daily_refresh.sql` | **scheduled, daily** | Reloads the last `REPROCESS_DAYS` days (late billing rows) |
| 6 | `06_views_trend.sql` | once | `v_capacity_trend_org` (avg + true peak) and `v_capacity_trend_breakdown` (avg) |
| 7 | `07_checks.sql` | after first load | Unclassified usage, reconciliation with a live count, missing days |
| 8 | `08_cost_tables.sql` | once | Table `cost_daily`: all services, gross / list / credits by type / net |
| 9 | `09_proc_load_cost.sql` | once | Procedure `load_cost(start, end)`: idempotent delete + insert |
| 10 | `10_views_cost.sql` | once | `v_cost_trend`, `v_cost_invoice_month`, `v_unit_cost` |
| 11 | `11_cost_checks.sql` | (a)(b) first; (c)(d) after load | Credit types, commitment-fee SKUs, invoice match, unit-cost sanity check |

Order: 0 → 1 → 2 → 3 → 8 → 9 → 4 (backfill both) → 6 → 10 → schedule 5 → checks 7 and 11. Step 4 and
step 5 call both procedures.

Design (context, components, data flow, data model, security, cost, ADRs):
[docs/architecture.md](docs/architecture.md). Scheduling and cost: [docs/scheduling.md](docs/scheduling.md). Dashboard recipes:
[docs/looker-studio.md](docs/looker-studio.md). Example output (made-up numbers):
[examples/sample_output.md](examples/sample_output.md).

## Outputs

| Object | Grain | Use it for |
|---|---|---|
| `capacity_org_daily` | day × scope (`all` / `VM` / `GKE node`) × metric | Headline numbers, true org peaks, peak hour |
| `capacity_daily` | day × project × BU × env × region × cluster × family × spot × metric | Drill-down (averages; per-row peaks) |
| `v_capacity_trend_org` | day / week / month / year | Trend charts with average and peak |
| `v_capacity_trend_breakdown` | day / week / month / year × dimensions | Stacked trend by BU, env, family, VM vs GKE; with `unit_hours` and cost for unit cost by any dimension |
| `cost_daily` | day × project × BU × env × service × region × cluster × cost type | Cost drill-down, all services |
| `v_cost_trend` | day / week / month / year × dimensions | Cost trend (gross, credits by type, net) |
| `v_cost_invoice_month` | invoice month × cost type | Matching the invoice |
| `v_unit_cost` | day / week / month / year × scope × metric | Cost per vCPU-hour, per GiB-month; discount vs list |

Metrics: `vcpu`, `ram_gib`, `disk_gib` (persistent disk + Hyperdisk), `local_ssd_gib`.

## Assumptions and limits

- **Allocated = billed while running.** Stopped VMs don't bill vCPU/RAM, so they are not counted; disks bill (and count) whether attached or not.
- **Compute Engine only.** Managed databases, GKE Autopilot (billed as pod resources under the GKE service) and serverless are out of scope.
- **Commitments, licences and sole-tenant node fees are excluded** (they are charges, not allocated VMs). VMs on sole-tenant nodes are therefore not counted.
- **Hourly resolution.** A VM running 10 minutes shows as 1/6 of its size in that hour. Peaks are busiest-hour averages, not instantaneous maxima.
- **SKU names vary by machine type and change over time.** Step 0 and check 7(a) show what the rules miss; widen the patterns in `01` if needed.
- **Peaks don't add up.** Sum of per-project peaks ≠ org peak. Use `capacity_org_daily` for peaks; the breakdown view shows averages only. **Costs do add up.**
- **Cost is in the billing currency** and assumes one billing account and currency per export table.
- **Commitment fees** are separate SKUs. Resource-based fees ("Cpu" / "Ram" in the SKU name) are added to org-wide unit cost; spend-based fees are shown in the cost trend but not allocated to a unit (check 11 (b)). VM vs GKE unit cost excludes fees.
- **Month-end figures move** until the invoice is final: the daily job reloads the previous month during the first 7 days of each month.
- Uses `cost_at_list`; if your export doesn't have that column, replace it with `NULL` in `01` and `09`.

## Development

```bash
python -m unittest discover -s tests -v    # renderer self-tests (standard library only)
```

Contributions welcome: keep everything generic and placeholder-based. Working with an AI coding
assistant? [CLAUDE.md](CLAUDE.md) lists the repo's rules and design invariants.

## Status

Written against the documented billing-export schema; **not yet validated on a production export**.
Run step 00 and the checks in 07 on your own data, and please open an issue for SKUs the rules miss.
What's next (validation, forecasting, CI, Terraform, utilisation): [ROADMAP.md](ROADMAP.md).
Design document as Word and PDF (for sharing offline): release
[docs-2026-12-21](https://github.com/Nanthagopal87/gcp-capacity-trend/releases/tag/docs-2026-12-21);
the source, which may be newer, is [docs/architecture.md](docs/architecture.md).

## Licence

MIT, see [LICENSE](LICENSE). Not an official Google product. Check the numbers against your own
inventory before using them for purchasing decisions.
