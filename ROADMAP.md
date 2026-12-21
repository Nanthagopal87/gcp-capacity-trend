# Roadmap

Proposed next steps, in suggested order. Nothing here is built yet; ideas and issues welcome.

## Phase 1 · Correctness
1. **Validate on a real export** (a small billing account is enough): run steps 00–11, confirm the
   `cost_at_list` column, credit-type names and SKU wording, then record it under "Status" in the README.
   (A small account on Basic support validates the billing SQL; the Recommender export in phase 4 needs
   a higher support tier.)
2. **Allocate spend-based commitment fees** (optional) to vCPU and RAM in proportion to list cost.
   Today they are not allocated, so unit cost reads low where they are used.
3. **Document newer credit types** (spend-based commitment changes, fee-offset rows) and which
   bucket each belongs in.
4. **Invoice month vs usage date:** invoice months follow Pacific time while `usage_date` follows
   `TIMEZONE`, so monthly totals by usage date never match the invoice exactly. Explain it in the docs.

## Phase 2 · Usefulness
5. **Forecast** capacity and monthly cost 3–6 months ahead with BigQuery ML (`ARIMA_PLUS`), with a
   confidence band.
6. **Per business unit sharing** with row-level security (row access policies or authorised views).
7. **FOCUS-aligned view** (FinOps Open Cost and Usage Specification: BilledCost, EffectiveCost,
   ListCost, …).
8. **Summary tables** (week and month grains materialised) so dashboards stay fast and cheap.
9. **Cost anomaly detection** on daily cost by service and business unit (BigQuery ML `ML.DETECT_ANOMALIES`).
10. **Driver-based forecast** option: business volume × unit cost, next to the trend forecast.
11. **Commitment effectiveness:** utilisation, coverage, effective savings rate and unused commitment
    cost per billing account × region × resource type, plus commitment headroom from the hourly
    baseline (minimum or 10th percentile over 30–90 days). Design: [docs/architecture.md](docs/architecture.md) § 14.5.
12. **Docs: FinOps mapping.** How the outputs map to FinOps Framework capabilities (allocation, reporting,
    unit economics, forecasting, workload optimisation) and to FOCUS.

## Phase 3 · Engineering
13. **CI** on GitHub Actions running the tests, with a status badge; optional SQL lint (sqlfluff).
14. **Terraform deployment:** dataset, scheduled query, least-privilege service account.
15. **First release** (`v0.1.0`), CHANGELOG, issue template for unclassified SKUs.
16. **CI dry-run** against a lab project using Workload Identity Federation (no keys).

## Phase 4 · Utilisation (future)
The billing export shows what was **allocated**, not what was **used**. This phase adds usage, finds idle
and oversized resources, and prices them with the unit cost already computed here:
waste cost = (allocated − p95 used) × unit cost. Sources, no-code first:

17. **Recommender export to BigQuery** (built in, via the BigQuery Data Transfer Service, source
    "Recommender"). Needs the Recommendations Exporter role at organisation level and BigQuery admin on
    the target. Daily snapshots of recommendations and insights (idle VMs, disks and IPs, machine-type
    rightsizing, commitments, GKE) for projects, folders and billing accounts, with savings estimates
    (negative amounts = savings). History starts when the organisation opts in (backfill is possible
    only after that); report the latest snapshot. Data passes through a global region: check data
    residency rules first. Adds a "potential savings by business unit" view (join on project number).
    **Needs a Standard, Enhanced or Premium support package:** on Basic support only committed use
    discount recommendations are exported. Recommendations are free (except Firewall Insights); the
    BigQuery storage and queries are small.
18. **Waste checks from Cloud Asset Inventory** (scheduled export to BigQuery): unattached disks, reserved
    but unused IP addresses, stopped VMs still carrying disks or IPs, resources missing the business-unit
    or environment label, each priced with the unit cost.
19. **VM CPU from Cloud Monitoring** (hypervisor metric, no agent needed): allocated vs used, daily mean
    and p95.
20. **GKE requested vs allocatable vs used** CPU and memory (GKE system metrics): packing waste and
    over-requesting per cluster and namespace.
21. **VM memory and disk use** where the Ops Agent runs, with agent coverage reported alongside.

Cloud Monitoring has **no built-in export to BigQuery**, so items 19–21 need a small separate module: a
scheduled job (e.g. Cloud Scheduler + Cloud Run job) calling the Monitoring API for 6–8 metrics, hourly
mean and p95, into a partitioned table. Google's reference architecture "Cloud Monitoring metric export"
describes the pattern. Metric retention is short, so **utilisation history starts when collection
starts**: start early.

## Not planned
- Pod or namespace cost inside GKE: needs GKE cost allocation turned on; documented, not modelled.
