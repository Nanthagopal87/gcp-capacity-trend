# Looker Studio recipes

Add the views as BigQuery data sources (`v_capacity_trend_org`, `v_capacity_trend_breakdown`).
Add a **grain** drop-down control (day / week / month / year) and a **metric** control
(vcpu / ram_gib / disk_gib) to every page.

| Chart | Source | Dimension | Breakdown | Metrics | Filters |
|---|---|---|---|---|---|
| Org trend, average vs peak | `v_capacity_trend_org` | `period_start` | none | `avg_allocated`, `peak_allocated` | `scope = all` |
| VM vs GKE nodes | `v_capacity_trend_org` | `period_start` | `scope` | `avg_allocated` | `scope != all` |
| By business unit (stacked area) | `v_capacity_trend_breakdown` | `period_start` | `bu` | SUM `avg_allocated` | |
| By environment | `v_capacity_trend_breakdown` | `period_start` | `environment` | SUM `avg_allocated` | |
| Machine-family mix (100% stacked bar) | `v_capacity_trend_breakdown` | `period_start` | `machine_family` | SUM `avg_allocated` | `metric = vcpu` |
| Top clusters | `v_capacity_trend_breakdown` | `gke_cluster` | none | SUM `avg_allocated` | `workload_type = GKE node`, latest month |
| Headline scorecards | `v_capacity_trend_org` | none | none | `avg_allocated`, `peak_allocated` | `grain = month`, latest `period_start` |

### Cost and unit cost

Add `v_cost_trend` and `v_unit_cost` as data sources; filter `cost_type = regular` on cost charts
unless you are matching the invoice.

| Chart | Source | Dimension | Breakdown | Metrics | Filters |
|---|---|---|---|---|---|
| Cost trend (stacked bar) | `v_cost_trend` | `period_start` | `service` (top 8 + other) | SUM `net_cost` | `cost_type = regular` |
| Cost by business unit | `v_cost_trend` | `period_start` | `bu` | SUM `net_cost` | `cost_type = regular` |
| Savings from credits | `v_cost_trend` | `period_start` | none | SUM of the `credits_*` columns (as positive) | |
| Unit cost trend | `v_unit_cost` | `period_start` | none | `cost_per_unit_hour` (vCPU) or `cost_per_unit_month` (GiB) | `scope = all`, one `metric` |
| Unit cost, VM vs GKE node | `v_unit_cost` | `period_start` | `scope` | `cost_per_unit_hour` | `scope != all` (excludes commitment fees) |
| Discount vs list | `v_unit_cost` | `period_start` | `metric` | `discount_vs_list` | `scope = all` |
| Unit cost by BU or machine family | `v_capacity_trend_breakdown` | `bu` or `machine_family` | none | calculated: SUM(`net_cost`) / SUM(`unit_hours`) | one `metric`, latest month |
| Invoice match | `v_cost_invoice_month` | `invoice_month` | `cost_type` | `net_cost` | |

Tips

- Label peaks as "busiest-hour average" so nobody reads them as instantaneous maxima.
- For growth, add a calculated field on the org view: month-over-month % of `avg_allocated`.
- Keep the breakdown charts on averages: sub-group peaks do not add up (see [method.md](method.md)).
- Costs do add up: stack them freely. For unit cost in a breakdown, always divide sums
  (SUM `net_cost` / SUM `unit_hours`), never average the per-row ratios.
- Show the latest month as "to date": credits for it are not final until early next month.
