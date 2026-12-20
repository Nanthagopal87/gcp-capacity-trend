# Method

## From billing rows to allocated capacity

The Cloud Billing **detailed** export (`gcp_billing_export_resource_v1_*`) has one row per resource, SKU
and usage window (normally one hour). The fields used:

| Field | Use |
|---|---|
| `usage_start_time` | The usage hour; converted to a local date with `TIMEZONE` |
| `service.description` | Filter: `Compute Engine` |
| `sku.description` | Which resource: core, RAM, PD capacity, Hyperdisk capacity, local SSD; machine family; spot |
| `usage.amount`, `usage.unit` | `seconds` for cores, `byte-seconds` for RAM and disks |
| `project.id`, `project.labels` | Project, business unit, environment |
| `location.region` | Region |
| `labels`, `system_labels` | `goog-k8s-cluster-name` marks GKE node VMs |
| `_PARTITIONTIME` | Export partition: used to limit how much is scanned |

Per hour:

```
allocated vCPU    = core-seconds  / 3600
allocated RAM GiB = byte-seconds  / 3600 / 1024^3
allocated disk GiB = byte-seconds / 3600 / 1024^3
```

Per day: **average** = sum of the 24 hourly values ÷ 24 (hours with nothing running count as zero);
**peak** = the largest hourly value. Week / month / year: average of daily averages, maximum of daily peaks.

## Why peaks need care

Peaks are not additive. If project A peaks at 09:00 with 100 vCPUs and project B at 21:00 with 80, the
org peak is not 180. The loader therefore computes **org peaks from the org-wide hourly total**
(`capacity_org_daily`, also split VM vs GKE node), and the breakdown view reports averages only.
`capacity_daily.peak_allocated` is the peak of that single row's combination and is useful for
drill-down only.

## Classification rules

| Metric | Unit | SKU pattern (case-insensitive) | Excluded |
|---|---|---|---|
| `vcpu` | seconds | `core` (whole word) or `vcpu` | commitment, sole tenancy, licence |
| `ram_gib` | byte-seconds | `ram` (whole word) or `memory` | storage / pd / disk wording |
| `disk_gib` | byte-seconds | `pd capacity`, `hyperdisk … capacity` | snapshot, image |
| `local_ssd_gib` | byte-seconds | `local storage`, `local ssd` | |

Machine family is read from the SKU text (`E2`, `N2D`, `C3`, `T2D` …); older SKUs without a family word
("Custom Instance Core", "Memory-optimized …") fall back to `n1/other`, `m1` or `c2`. Spot = SKU text
contains `spot` or `preemptible`.

SKU wording differs between machine series and changes over time. Always run `00_discover_skus.sql`
and `07_checks.sql (a)` on your own export, and widen the patterns in `01_fn_capacity_hourly.sql` if a
capacity SKU shows up unclassified. If your Hyperdisk SKUs use a unit other than `byte-seconds`, they
will appear in step 0 as unclassified: add a rule for that unit.

## GKE

GKE Standard node pools are Compute Engine VMs; GKE adds the `goog-k8s-cluster-name` label, which the
billing export carries (in `labels`, or `system_labels` on some exports). Rows with it are reported as
`GKE node`, with the cluster name; everything else is `VM`. GKE Autopilot is billed per pod resource
under the Kubernetes Engine service and is not included.

## Accuracy

- Billing rows can arrive or be corrected a few days late: the daily job reloads the last
  `REPROCESS_DAYS` days.
- Hourly granularity smooths short spikes. For minute-level peaks use Cloud Monitoring instead.
- Reconcile once: `07_checks.sql (b)` against a live count of running instances. Expect the billing
  figure to be close to, and usually slightly below, the live count (it is an hourly average).

## Cost and unit cost

The detailed export carries the charge on every row: the same data as the invoice, broken down by
resource and hour.

| Field | Use |
|---|---|
| `cost` | Charge after contract pricing, before credits → `gross_cost` |
| `cost_at_list` | Same usage at list price → `list_cost` (discount vs list) |
| `credits[]` | Negative amounts by `type`: committed use, sustained use, discounts, promotions, free tier |
| `cost_type` | `regular`, `tax`, `adjustment`, `rounding_error` (only `regular` is tied to resources) |
| `invoice.month`, `currency` | Invoice matching; one currency per billing account |

**Net cost = `cost` + sum of credits.** Two places use it:

1. **`capacity_daily`** carries the cost of exactly the rows counted as capacity (same classification),
   so `net_cost ÷ (avg_allocated × 24)` is the cost per vCPU-hour or GiB-hour with no mismatch.
2. **`cost_daily`** covers every service, for the cost trend and for matching the invoice. Credits are
   split by type so you can see how much committed use, sustained use and discounts save.

**Unit cost (`v_unit_cost`)** = (resource net cost + commitment fees) ÷ unit-hours, per period.
Per month = per hour × 730. Committed use discounts appear twice in the data: a credit on the usage
rows (lowers net cost) and a separate fee SKU (the commitment you pay). Adding the fee back gives the
real effective price. Resource-based fees name their resource ("Cpu", "Ram") and are allocated to that
metric org-wide; spend-based fees don't and are left unallocated (decide your own rule if they are
large). VM vs GKE node unit cost therefore excludes fees.

What to read from it: is the cost per vCPU-hour falling as usage grows (better discounts, cheaper
machine families), and how far below list price you are (`discount_vs_list`).

Caveats: credits and corrections keep arriving until the invoice is final (early next month); usage
dates near month ends can belong to either invoice month (use `v_cost_invoice_month` to match the
invoice); GKE pod or namespace cost needs GKE cost allocation turned on and is not modelled here.
