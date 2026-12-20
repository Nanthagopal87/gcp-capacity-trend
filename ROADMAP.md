# Roadmap

Proposed next steps, in suggested order. Nothing here is built yet; ideas and issues welcome.

## Phase 1 · Correctness
1. **Validate on a real export** (a small billing account is enough): run steps 00–11, confirm the
   `cost_at_list` column, credit-type names and SKU wording, then record it under "Status" in the README.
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

## Phase 3 · Engineering
9. **CI** on GitHub Actions running the tests, with a status badge; optional SQL lint (sqlfluff).
10. **Terraform deployment:** dataset, scheduled query, least-privilege service account.
11. **First release** (`v0.1.0`), CHANGELOG, issue template for unclassified SKUs.
12. **CI dry-run** against a lab project using Workload Identity Federation (no keys).

## Phase 4 · Utilisation (future)
Allocated capacity (billing) vs **used** capacity (monitoring), to find idle and oversized resources and
price them with the unit cost already computed here.

- Sources: Cloud Monitoring metrics (VM CPU utilisation; memory needs the Ops Agent), GKE requested vs
  allocatable vs used CPU and memory, and Recommender (idle VMs, machine-type rightsizing) exported to
  BigQuery.
- A separate module with its own loader (a scheduled job reading the Monitoring API into BigQuery).
  Design first: which metrics, how to summarise them (daily p95 vs average), API read cost.

## Not planned
- Pod or namespace cost inside GKE: needs GKE cost allocation turned on; documented, not modelled.
