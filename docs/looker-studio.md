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

Tips

- Label peaks as "busiest-hour average" so nobody reads them as instantaneous maxima.
- For growth, add a calculated field on the org view: month-over-month % of `avg_allocated`.
- Keep the breakdown charts on averages: sub-group peaks do not add up (see [method.md](method.md)).
