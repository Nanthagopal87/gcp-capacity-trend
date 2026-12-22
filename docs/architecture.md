# Architecture Design Document (ADD)

**gcp-capacity-trend**: org-wide compute capacity, cost and unit cost from the Cloud Billing detailed
export, with forecasting and utilisation planned.

| | |
|---|---|
| Status | Phases 0 (capacity) and 1a (cost, unit cost) written; **not yet validated on a production export**. Forecast and utilisation are planned ([ROADMAP.md](../ROADMAP.md)). |
| Audience | Platform, FinOps and finance engineers; anyone deploying or reviewing the toolkit |
| Related | [method.md](method.md) (calculations), [scheduling.md](scheduling.md), [looker-studio.md](looker-studio.md), [ROADMAP.md](../ROADMAP.md) |

---

## 1. Purpose and scope

Platform leaders are asked the same questions every quarter: how much compute do we run, how fast is
it growing, what does it cost, what does one vCPU cost us, and how much of it is wasted. This toolkit
answers them from data the organisation already has, the **Cloud Billing detailed export in BigQuery**,
with no agents and with history as far back as the export goes.

**In scope (built):**
- Allocated capacity of Compute Engine VMs and GKE Standard nodes: vCPU, RAM, persistent disk /
  Hyperdisk, local SSD. Daily average and busiest-hour peak; day → week → month → year.
- Cost of all services: gross, list, credits by type, net; by service, business unit, environment.
- Unit cost: per vCPU-hour and per GiB-month, with discount against list price.

**In scope (planned):** forecast and cost anomaly detection (BigQuery ML), commitment effectiveness, utilisation (allocated vs
used) and waste in money terms from Cloud Asset Inventory, Recommender and Cloud Monitoring (section 14),
Terraform deployment, CI.

**Out of scope:** managed databases' internal capacity, GKE Autopilot pod capacity, serverless, pod or
namespace cost (needs GKE cost allocation), real-time (sub-hour) monitoring.

## 2. Stakeholders and questions

| Stakeholder | Questions answered | Main output |
|---|---|---|
| Head of platform / infrastructure | Capacity trend, average vs peak, growth, VM vs GKE | `v_capacity_trend_org` |
| Business-unit leads | My share of capacity and cost; my unit cost | `v_capacity_trend_breakdown`, `v_cost_trend` |
| FinOps / finance | Cost by service, credits, invoice match, unit economics | `v_cost_trend`, `v_cost_invoice_month`, `v_unit_cost` |
| Platform engineers | Machine-family mix, cluster sizes, commitment planning | breakdown views |
| (Planned) capacity planners | Forecast 3–6 months, headroom, waste | forecast and utilisation views |

## 3. Requirements

### Functional
| ID | Requirement | Status |
|---|---|---|
| FR1 | Allocated vCPU, RAM, disk and local SSD per hour, from billing usage | Built |
| FR2 | Daily average and daily peak; org peak computed from the org-wide hourly total | Built |
| FR3 | Breakdown by project, BU, environment, region, cluster, machine family, spot, VM vs GKE node | Built |
| FR4 | Trend at day / week / month / year grain | Built |
| FR5 | Cost (gross, list, credits by type, net) for all services, by the same dimensions plus service | Built |
| FR6 | Unit cost per vCPU-hour and per GiB-month, including commitment fees org-wide | Built |
| FR7 | Totals by invoice month for matching the invoice | Built |
| FR8 | Data-quality checks: unclassified SKUs, missing days, invoice match, unit-cost sanity | Built |
| FR9 | Forecast capacity and cost; flag cost anomalies | Planned |
| FR10 | Utilisation (allocated vs used) and waste cost | Planned |
| FR11 | Commitment effectiveness: utilisation, coverage, savings rate, unused commitment cost; commitment headroom from the hourly baseline | Planned |

### Non-functional
| ID | Requirement | How it is met |
|---|---|---|
| NFR1 | **Low running cost** | Partition-filtered reads; small result tables; dashboards never read the export |
| NFR2 | **Freshness D+1**, corrected for late billing rows | Daily reload of a trailing window; previous month reloaded in the first 7 days |
| NFR3 | **Idempotent, re-runnable loads** | Delete + insert of the date range inside one transaction |
| NFR4 | **History without prior collection** | Billing export already holds history; backfill from any date |
| NFR5 | **No agents, no application runtime** | BigQuery SQL only: table function, procedures, views, scheduled query |
| NFR6 | **Portable and reviewable** | Plain SQL with `${PLACEHOLDERS}`; three equivalent renderers; nothing environment-specific committed |
| NFR7 | **Least privilege** | Read-only on the billing dataset; write only on the target dataset |
| NFR8 | **Correct aggregation semantics** | Peaks never summed; costs always summed; unit cost = sum ÷ sum |

## 4. Constraints and assumptions

- The **detailed (resource-level) billing export** is enabled and ingestion-time partitioned
  (`_PARTITIONTIME`). One billing account and one currency per export table.
- **Hourly resolution:** billing rows cover one usage hour, so peaks are busiest-hour averages.
- **"Allocated" means billed while running.** Stopped VMs bill no vCPU or RAM; disks bill always.
- **SKU wording varies** by machine series and over time; classification is pattern-based and must be
  checked against the real export (step 00, checks 07 and 11).
- Billing rows arrive and are corrected for several days; credits for a month settle early the next month.

## 5. Architecture overview

### 5.1 Context

```mermaid
flowchart LR
  subgraph GCP["Google Cloud organisation"]
    VM["Compute Engine VMs<br/>and GKE nodes"]
    SVC["Other services<br/>(databases, network, …)"]
  end
  BILL[("Cloud Billing<br/>detailed export<br/>(BigQuery)")]
  TK["gcp-capacity-trend<br/>(SQL in BigQuery)"]
  BI["Looker Studio<br/>dashboards"]
  USERS(["Platform, FinOps,<br/>BU leads"])

  VM -- "usage + cost rows" --> BILL
  SVC -- "cost rows" --> BILL
  BILL -- "read, partition-filtered" --> TK
  TK -- "small result tables and views" --> BI
  BI --> USERS
```

### 5.2 Components (built and planned)

```mermaid
flowchart TB
  subgraph SRC["Sources"]
    EXP[("Billing detailed export<br/>gcp_billing_export_resource_v1_*")]
    REC[("Recommender export<br/>(planned)")]
    CAI[("Asset Inventory export<br/>(planned)")]
    MON[("Monitoring metrics table<br/>(planned, via exporter job)")]
  end

  subgraph TGT["Target dataset"]
    FN["capacity_hourly(start, end)<br/>table function"]
    PC["load_capacity(start, end)<br/>procedure"]
    PK["load_cost(start, end)<br/>procedure"]
    CD[("capacity_daily")]
    COD[("capacity_org_daily")]
    KD[("cost_daily")]
    V1["v_capacity_trend_org"]
    V2["v_capacity_trend_breakdown"]
    V3["v_cost_trend<br/>v_cost_invoice_month"]
    V4["v_unit_cost"]
    F["forecast + anomaly models<br/>(planned, BigQuery ML)"]
    U["utilisation and waste views<br/>(planned)"]
  end

  SCH["Scheduled query<br/>05_daily_refresh (daily)"]
  BI["Looker Studio"]

  SCH --> PC & PK
  EXP --> FN --> PC
  PC --> CD & COD
  EXP --> PK --> KD
  COD --> V1
  CD --> V2
  KD --> V3
  CD --> V4
  KD --> V4
  COD -.-> F
  KD -.-> F
  REC -.-> U
  CAI -.-> U
  MON -.-> U
  CD -.-> U
  V1 & V2 & V3 & V4 --> BI
  F -.-> BI
  U -.-> BI
```

| Component | File | Responsibility |
|---|---|---|
| SKU discovery | `00_discover_skus.sql` | Shows how the rules classify the export's SKUs before anything is built |
| `capacity_hourly` | `01_fn_capacity_hourly.sql` | **Single place for the capacity rules**: classifies rows into metrics, converts usage to allocated units, carries the rows' cost |
| Result tables | `02_tables.sql`, `08_cost_tables.sql` | `capacity_daily`, `capacity_org_daily`, `cost_daily` (partitioned by date, clustered) |
| Loaders | `03_proc_load_capacity.sql`, `09_proc_load_cost.sql` | Idempotent delete + insert per date range in one transaction |
| Runs | `04_backfill.sql`, `05_daily_refresh.sql` | One-off history load; daily scheduled refresh |
| Views | `06_views_trend.sql`, `10_views_cost.sql` | Grain expansion (day / week / month / year), unit cost |
| Checks | `07_checks.sql`, `11_cost_checks.sql` | Unclassified usage, missing days, live-count reconciliation, invoice match, unit-cost sanity |
| Renderers | `render.py`, `render.ps1`, `render.sh` | Fill `${PLACEHOLDERS}` from `config.env` into `out/` |

## 6. Data flow

### 6.1 Daily refresh

```mermaid
sequenceDiagram
  autonumber
  participant S as Scheduled query, daily
  participant P1 as load_capacity
  participant F as capacity_hourly
  participant E as Billing export
  participant T as Result tables
  participant P2 as load_cost
  S->>S: window = last REPROCESS_DAYS days<br/>(from the 1st of last month if today ≤ 7th)
  S->>P1: CALL load_capacity(start, end)
  P1->>F: SELECT hourly rows for the window
  F->>E: read partitions from start − EXPORT_LAG_DAYS to end + LATE_ROW_DAYS
  E-->>F: usage + cost rows (Compute Engine)
  F-->>P1: hourly allocation + cost by dimension
  P1->>T: transaction: delete window, insert capacity_daily and capacity_org_daily
  S->>P2: CALL load_cost(start, end)
  P2->>E: read the same partition range (all services)
  P2->>T: transaction: delete window, insert cost_daily
  Note over T: Views compute grains on read, Looker reads views only
```

### 6.2 Backfill
`04_backfill.sql` calls both procedures from `BACKFILL_START` to yesterday; any other range is loaded by
calling the procedures with its dates. Each call reads only its range's partitions (plus
`EXPORT_LAG_DAYS` before and `LATE_ROW_DAYS` after), so large exports can be loaded month by month at
no extra scan. Re-running any range is safe (NFR3).

## 7. Data model

```mermaid
erDiagram
  capacity_daily {
    DATE usage_date
    STRING project_id
    STRING bu
    STRING environment
    STRING region
    STRING gke_cluster
    STRING workload_type
    STRING machine_family
    BOOL is_spot
    STRING metric
    FLOAT64 avg_allocated
    FLOAT64 peak_allocated
    FLOAT64 gross_cost
    FLOAT64 list_cost
    FLOAT64 credits
    FLOAT64 net_cost
  }
  capacity_org_daily {
    DATE usage_date
    STRING scope
    STRING metric
    FLOAT64 avg_allocated
    FLOAT64 peak_allocated
    TIMESTAMP peak_hour
  }
  cost_daily {
    DATE usage_date
    STRING invoice_month
    STRING project_id
    STRING bu
    STRING environment
    STRING service
    STRING cost_type
    BOOL is_commitment_fee
    STRING fee_metric
    FLOAT64 gross_cost
    FLOAT64 credits_committed_use
    FLOAT64 credits_sustained_use
    FLOAT64 net_cost
  }
  capacity_daily }o--|| capacity_org_daily : "rolls up to (avg only)"
  cost_daily }o--o{ capacity_daily : "fees join by date + metric"
```

| Object | Grain | Partition / cluster | Additive? |
|---|---|---|---|
| `capacity_daily` | day × project × BU × env × region × cluster × workload × family × spot × metric | `usage_date` / metric, bu, environment, workload_type | Averages and costs: yes. **Peaks: no** |
| `capacity_org_daily` | day × scope (`all`, `VM`, `GKE node`) × metric | `usage_date` / metric, scope | Peaks are true org peaks |
| `cost_daily` | day × invoice month × project × BU × env × service × region × workload × cluster × cost type × fee flags × currency | `usage_date` / service, bu, environment, cost_type | Yes |
| `v_capacity_trend_org` | grain × period × scope × metric | view | — |
| `v_capacity_trend_breakdown` | grain × period × dimensions × metric (with `unit_hours`, cost) | view | Averages over days loaded |
| `v_cost_trend`, `v_cost_invoice_month` | grain × period × dimensions; invoice month × cost type | view | Yes |
| `v_unit_cost` | grain × period × scope × metric | view | Ratios: compute from sums only |

Metrics: `vcpu`, `ram_gib`, `disk_gib`, `local_ssd_gib`. Costs are in the billing currency.

## 8. Key calculations

| Quantity | Formula | Why |
|---|---|---|
| Allocated per hour | vCPU = core-seconds ÷ 3600; GiB = byte-seconds ÷ 3600 ÷ 1024³ | One billing row = one usage hour |
| Daily average | Σ hourly ÷ 24 | Hours with nothing running count as zero |
| Daily peak | max hourly | Busiest-hour average |
| **Org peak** | max over hours of (Σ all rows in that hour) | Sub-group peaks happen at different hours and don't add up |
| Period average | mean of daily averages over days loaded | Partial groups not overstated |
| Net cost | `cost` + Σ credits (credits are negative) | Matches the invoice logic |
| Unit-hours | Σ daily average × 24 | vCPU-hours or GiB-hours in the period |
| **Unit cost** | (net cost of the capacity rows + resource-based commitment fees) ÷ unit-hours; per month × 730 | Committed use discounts show as a credit on usage *and* a separate fee; adding the fee back gives the true price |
| Discount vs list | 1 − effective ÷ list | Value of commitments and discounts |

Details and caveats: [method.md](method.md).

## 9. Processing, scheduling and freshness

- **Daily scheduled query** (`05_daily_refresh.sql`) after the export settles, e.g. 06:00 local time.
- **Window:** last `REPROCESS_DAYS` complete days; from the 1st of the previous month during the first
  7 days of a month, so late credits for a closed month are captured.
- **Day boundary:** `DATE(usage_start_time, TIMEZONE)` everywhere. Invoice months follow the billing
  account's time zone, so usage-date months and invoice months differ slightly at month ends.
- **Freshness:** data to yesterday (D+1); the latest month is "to date" and not final until early the next month.

## 10. Security and access

| Identity | Permissions | Scope |
|---|---|---|
| Scheduled-query service account | BigQuery Data Viewer | Billing export dataset (read only) |
| | BigQuery Data Editor + Job User | Target dataset / project |
| Dashboard viewers | BigQuery Data Viewer on views (or a reporting dataset of authorised views) | Target dataset |
| (Planned) BU-level viewers | Row access policies or authorised views filtered by BU | Per BU |

- **Data sensitivity:** billing data reveals spend, suppliers' prices and project structure. Keep the
  target dataset in the same location and access boundary as the billing export.
- **No secrets** in the toolkit: no keys, no credentials; runs under the scheduler's service account.
- **Public repository hygiene:** placeholders only; `config.env` and `out/` are git-ignored; tests
  check that every placeholder is documented and every export read is partition-filtered.

## 11. Cost of running it

| Driver | Typical size | Control |
|---|---|---|
| Daily refresh scan | ≈ (REPROCESS_DAYS + EXPORT_LAG_DAYS) days of export, read twice (capacity, cost); 5–6 weeks during the first 7 days of a month | `_PARTITIONTIME` filter in every export read |
| Backfill | One pass over the export from `BACKFILL_START`, twice | Dry-run first; partition filter bounded on both sides, so month-by-month loads cost the same as one |
| Storage | Result tables: a small fraction of the export | Partitioned; optional partition expiry |
| Dashboards | Read views over small tables | Never point Looker at the export |

Estimate a run with `bq query --dry_run` (see [scheduling.md](scheduling.md)).

## 12. Operations and data quality

- **Failure alerting:** enable email and/or Pub/Sub run notifications on the scheduled query (BigQuery
  Data Transfer Service settings).
- **Recovery:** re-run the failed range with `CALL load_capacity(...)` / `CALL load_cost(...)`; loads
  are idempotent.
- **Checks:** after the first load and monthly: unclassified SKUs (07 a), live-count reconciliation
  (07 b), missing days (07 c), credit types and commitment-fee SKUs (11 a, b), invoice match (11 c),
  unit-cost sanity (11 d).
- **Rule maintenance:** new machine series or SKU wording → widen the patterns in `01` (and the
  mirrored ones in `00` and `07 (a)`), re-run the affected range.

## 13. Deployment

1. Copy `config.example.env` to `config.env`, fill in the billing table, target dataset, time zone and label keys.
2. Render (`render.py`, `render.ps1` or `render.sh`) → `out/*.sql`.
3. Run in order: 00 → 01 → 02 → 03 → 08 → 09 → 04 (backfill) → 06 → 10; schedule 05; run checks 07 and 11.
4. Connect Looker Studio to the views ([looker-studio.md](looker-studio.md)).

Planned: Terraform for the dataset, scheduled query (`google_bigquery_data_transfer_config`) and
service account; CI running the tests and a keyless dry-run.

## 14. Planned extensions: utilisation and waste

The billing export records what was **allocated** (billed while running), never what was **used** or
whether a billed resource is doing anything. Three more sources close that gap. They are separate
modules with their own loaders (ADR 010), added in this order: no code first.

### 14.1 Which source answers what

| Source | Tells you | How it reaches BigQuery | Cadence and history | Prerequisites and cost |
|---|---|---|---|---|
| **Billing detailed export** (built) | What was allocated and what it cost | Built-in export | Hourly rows; history from when the export was enabled | None beyond the export |
| **Cloud Asset Inventory** | What exists **now** and how it is configured: state, attachments, labels, size | `exportAssets` to BigQuery (built-in export, triggered on a schedule) | Point-in-time snapshot; the API keeps ~35 days of change history, so **daily exports build longer history** | Asset Inventory viewer on the organisation; free API; small BigQuery storage |
| **Recommender** | Google's own findings: idle VMs / disks / IPs, machine-type rightsizing, commitments, with savings estimates | BigQuery Data Transfer Service, source "Recommender" (built-in, daily) | Daily snapshots from opt-in; backfill only after opt-in | Org-level Recommendations Exporter role; **Standard or higher support package** (Basic exports commitment recommendations only) |
| **Cloud Monitoring** | What was **used**: CPU (no agent), memory and disk (Ops Agent), GKE requests vs usage | **No built-in export**: a scheduled job calls the Monitoring API | Hourly aggregates; short metric retention, so **history starts when collection starts** | Metrics scope over the projects; API quotas and read cost |

### 14.2 Cloud Asset Inventory: design

**Purpose.** Find resources that are billed but idle by configuration, and keep labels clean before
cost becomes unallocated. It complements Recommender (Google's analysis) with rules you control.

**Export.** A daily job exports selected asset types for the organisation into BigQuery, one table per
asset type, partitioned by read time:

```
gcloud asset export --organization=<ORG_ID> \
  --content-type=resource \
  --asset-types=compute.googleapis.com/Instance,compute.googleapis.com/Disk,compute.googleapis.com/Address,compute.googleapis.com/Snapshot \
  --bigquery-table=projects/<PROJECT>/datasets/<DATASET>/tables/assets \
  --per-asset-type --partition-key=read-time --output-bigquery-force
```

- **Trigger:** Cloud Scheduler → Workflows (Cloud Asset connector) or a Cloud Run job, once a day after
  the billing refresh. The export is a long-running operation; the job waits for it to finish.
- **Identity:** a service account with Cloud Asset Viewer on the organisation and BigQuery write
  access on the target dataset. If the dataset is in another project, the Cloud Asset service agent
  also needs BigQuery write access there (check the current Asset Inventory docs when deploying).
- **Retention:** set a partition expiry on the asset tables (e.g. 400 days) to bound storage.

**Waste rules (first set).** Each rule reads the latest snapshot and produces one row per finding:

| Rule | Asset type | Condition (from `resource.data`) | Priced with |
|---|---|---|---|
| Unattached disk | Disk | no `users` (not attached to any VM) | disk size × disk unit cost per GiB-month (`v_unit_cost`) |
| Reserved IP not in use | Address | `status = RESERVED` | the address's own billed cost (billing export) or list price |
| Stopped VM still holding resources | Instance + Disk + Address | instance `status = TERMINATED` with attached disks or static IPs | the attached disks' and IPs' cost |
| Old snapshot | Snapshot | older than a retention threshold, or source disk deleted | snapshot storage cost (billing export) |
| Missing allocation labels | all types | no business-unit or environment label | the resource's cost in the last 30 days (shown as unallocated) |

**Joining to cost.** Asset names look like
`//compute.googleapis.com/projects/<project-id>/zones/<zone>/disks/<name>`, with the numeric ID in
`resource.data`. Billing rows identify resources by `resource.name` / `resource.global_name`, which may
use the project **number** and resource **ID** instead. The join key (ID, or project + zone + name) is
confirmed on a real export before the rules are built (phase 1 validation).

**Outputs (planned).** `waste_findings` (date, resource, asset type, rule, project, BU, environment,
estimated monthly cost) and `v_waste_summary` (by rule, BU, month), feeding a "waste by business unit"
dashboard page next to Recommender's savings.

### 14.3 Recommender: design

Built-in transfer into `recommendations_export` and `insights_export` (date-partitioned). Reports use
the latest partition; savings come from `primary_impact.cost_projection.cost` (`units` + `nanos`,
negative = saving), joined to BU labels on the project number (`cloud_entity_id`). Data passes through
a global region during export: check residency rules before enabling. Planned output:
`v_recommender_savings` (by recommender type, BU, priority).

### 14.4 Cloud Monitoring exporter: design

A Cloud Run job, scheduled daily, calls `timeSeries.list` for 6–8 metrics across the metrics scope,
aligned per hour (mean and p95), and writes `utilisation_hourly` (partitioned by date). First metrics:
VM CPU utilisation (hypervisor, no agent); GKE container CPU / memory request and usage, node
allocatable; then VM memory and disk where the Ops Agent runs, with agent coverage reported.
Waste cost = (allocated − p95 used) × unit cost.

### 14.5 Commitment effectiveness

**Purpose.** Show whether committed use discounts are working: are we using what we bought, are we
committing enough, what do they save, and what is wasted.

| Measure | Question | Formula (per billing account × region × resource type; day or month) |
|---|---|---|
| Utilisation | Using what we bought? | covered usage ÷ committed amount |
| Coverage | Committing enough? | covered usage ÷ eligible usage (covered + on-demand) |
| Effective savings rate | What did they save? | savings ÷ on-demand-equivalent cost |
| Unused commitment cost | What was wasted? | commitment fee × (1 − utilisation) |

**Source data (billing export only).**
- **Resource-based commitments:** fee rows ("Commitment v1: Cpu / Ram in <region> …") carry the
  committed amount in core-seconds or byte-seconds; usage rows carry `COMMITTED_USAGE_DISCOUNT`
  credits. Covered usage ≈ usage × (−credit ÷ on-demand cost of the row).
- **Spend-based commitments:** committed in money per hour; utilisation = covered eligible spend ÷
  commitment. The way these appear in the export has been changing: confirm with checks 11 (a) and
  (b) before building.
- **Scope:** commitments can be shared across the billing account, so measure at **billing account ×
  region × resource type**, never per project.

**Commitment headroom.** From `capacity_hourly`: the minimum (or 10th percentile) of hourly usage per
region and machine family over the last 30–90 days is the always-on baseline. Baseline − committed =
**room to commit more** (positive) or **over-committed** (negative). Recommender's commitment
recommendations (exported even on Basic support) are shown alongside as a second opinion.

**Outputs (planned).** `v_commitment_effectiveness` and `v_commitment_headroom`. Validate once against
the Cloud Billing console's committed use discount analysis report.

### 14.6 Data flow with the extensions

```mermaid
flowchart LR
  BILL[("Billing export")] --> CAP["capacity + cost<br/>(built)"]
  CAI[("Asset Inventory<br/>daily export")] --> WR["waste rules"]
  REC[("Recommender<br/>daily transfer")] --> RS["recommender savings"]
  MON["Monitoring API"] --> JOB["exporter job<br/>(Cloud Run)"] --> UT[("utilisation_hourly")]
  CAP --> UC["v_unit_cost"]
  UC --> WR
  UC --> WC["waste cost =<br/>(allocated − p95 used) × unit cost"]
  UT --> WC
  CAP --> WC
  WR --> DASH["Looker Studio:<br/>waste and savings by BU"]
  RS --> DASH
  WC --> DASH
```

## 15. Architecture decisions (ADR summary)

| ADR | Decision | Alternatives considered | Rationale |
|---|---|---|---|
| 001 | **Billing detailed export as the source** of capacity | Asset Inventory snapshots; Monitoring metrics | History already exists; no collection to build; covers every project; carries cost on the same rows |
| 002 | **Hourly allocation → daily average and busiest-hour peak** | Daily totals only; instantaneous maxima | Billing resolution is hourly; average and peak answer different questions |
| 003 | **Separate org table for true peaks** | Summing peaks in breakdowns | Peaks are not additive; a wrong org peak is worse than none |
| 004 | **Pure SQL + placeholder rendering**, no application runtime | Python service, dbt, Dataform | Runs anywhere BigQuery runs; easy to review; nothing to host. dbt or Dataform remain good options for teams that already use them |
| 005 | **Delete + insert per date range in one transaction** | MERGE; append-only with dedup | Simple, idempotent, handles late corrections |
| 006 | **Cost carried on the capacity rows** | Join cost to capacity by SKU later | Same rows and rules give a consistent unit cost by construction |
| 007 | **Commitment fees allocated org-wide only** (resource-based to vCPU / RAM; spend-based unallocated) | Allocate to BUs or VM vs GKE | No objective split without an organisation-specific rule; documented, with an option planned |
| 008 | **Grains as views** over daily tables | Materialised weekly / monthly tables | Small tables make views cheap; summary tables planned for very large organisations |
| 009 | **Trailing reload window widened at month start** | Fixed window | Captures late credits for the closed month at modest extra scan |
| 010 | **Utilisation as a separate module, no-code sources first** (Recommender, Asset Inventory, then a Monitoring exporter) | Fold monitoring into the billing pipeline | Different source, cadence and retention; Monitoring has no built-in BigQuery export |
| 011 | **Looker Studio** as the reference BI | Other BI tools | Free, native BigQuery connector; any BI tool can read the views |
| 012 | **Daily Asset Inventory exports to BigQuery** for configuration-based waste rules | Asset Inventory API history only; Recommender only | API history is ~35 days; own rules cover cases Recommender doesn't (labels, stopped VMs holding resources) and need no support tier |
| 013 | **Waste priced with the toolkit's own unit cost** | List prices; Recommender estimates only | One consistent cost basis across capacity, waste and savings; Recommender estimates shown alongside, not mixed in |
| 014 | **Commitment effectiveness measured at billing account × region × resource type**, sized from the hourly baseline | Per-project measures; monthly averages | Shared commitments apply anywhere in the billing account; the hourly minimum is the safe commitment level, a monthly average over-commits |

## 16. Risks and open questions

| Risk | Impact | Mitigation |
|---|---|---|
| SKU wording changes or a new machine series | Capacity under-counted | Step 00, check 07 (a), pattern updates, re-run range |
| `cost_at_list` or credit types differ in an export | Load fails or credits land in "other" | Check 11 (a); documented fallback (`NULL` for list cost) |
| Spend-based commitment fees unallocated | Unit cost reads low | Planned allocation option; shown separately in the cost trend |
| Very large exports | Slow or costly backfill | Month-by-month backfill; dry-runs |
| Misreading peaks or partial months | Wrong decisions | Labels in views and dashboards: "busiest-hour average", "to date" |
| Not yet validated on a production export | Unknown defects | Phase 1 of the roadmap: validate, then record it in the README |
| Asset Inventory and billing identify resources differently | Waste rows can't be priced | Confirm the join key on a real export before building the rules |
| Recommender export needs a paid support tier | No Recommender data on Basic support | Asset Inventory rules and the Monitoring exporter still work |

## 17. Roadmap

See [ROADMAP.md](../ROADMAP.md): phase 1 correctness, phase 2 forecasting / anomalies / FOCUS,
phase 3 CI and Terraform, phase 4 utilisation and waste cost.

## 18. Glossary

| Term | Meaning |
|---|---|
| Allocated | Capacity billed while running (not what was used) |
| Peak | Busiest-hour average of a total, not an instantaneous maximum |
| Scope | `all`, `VM` or `GKE node` in the org-level outputs |
| Unit-hours | vCPU-hours or GiB-hours |
| Net cost | Cost after all credits |
| Commitment fee | The separate charge for a committed use discount |
| Grain | Day, week (ISO), month or year aggregation |
