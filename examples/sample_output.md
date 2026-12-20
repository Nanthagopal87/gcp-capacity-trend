# Sample output (made-up numbers)

Illustrative only: invented figures to show the shape of the results, not from any real organisation.

`v_capacity_trend_org`, `grain = 'month'`, `scope = 'all'`:

| period_start | metric | avg_allocated | peak_allocated | days_in_period |
|---|---|---|---|---|
| 2025-10-01 | vcpu | 1,210.4 | 1,388.0 | 31 |
| 2025-11-01 | vcpu | 1,256.9 | 1,421.5 | 30 |
| 2025-12-01 | vcpu | 1,301.2 | 1,502.0 | 31 |
| 2025-12-01 | ram_gib | 5,120.7 | 5,804.3 | 31 |
| 2025-12-01 | disk_gib | 61,450.0 | 61,980.0 | 31 |

`capacity_org_daily`, one day:

| usage_date | scope | metric | avg_allocated | peak_allocated | peak_hour |
|---|---|---|---|---|---|
| 2025-12-15 | all | vcpu | 1,318.6 | 1,502.0 | 2025-12-15 05:00:00 UTC |
| 2025-12-15 | GKE node | vcpu | 742.1 | 836.0 | 2025-12-15 05:00:00 UTC |
| 2025-12-15 | VM | vcpu | 576.5 | 668.0 | 2025-12-15 04:00:00 UTC |

Reading it: the org averaged ~1,300 vCPUs in December, about 7.5% above October, with a busiest hour of
1,502 vCPUs. Disk barely moves between average and peak because disks bill whether VMs run or not.

## Cost (made-up numbers, in an unnamed billing currency)

`v_unit_cost`, `grain = 'month'`, `scope = 'all'`, December 2025:

| metric | unit_hours | resource_net_cost | commitment_fees | cost_per_unit_hour | cost_per_unit_month | list_per_unit_hour | discount_vs_list |
|---|---|---|---|---|---|---|---|
| vcpu | 968,093 | 18,423.40 | 4,100.00 | 0.0233 | 16.98 | 0.0316 | 26.4% |
| ram_gib | 3,809,801 | 10,950.00 | 1,750.00 | 0.0033 | 2.43 | 0.0042 | 21.4% |
| disk_gib | 45,718,800 | 6,262.85 | 0.00 | 0.0001 | 0.10 | 0.0001 | 0.0% |

`v_cost_trend`, `grain = 'month'`, `cost_type = 'regular'`, December 2025, by service:

| service | gross_cost | credits (all types) | net_cost |
|---|---|---|---|
| Compute Engine | 54,630.00 | −6,320.00 | 48,310.00 |
| Cloud SQL | 10,400.00 | −600.00 | 9,800.00 |
| Networking | 5,600.00 | 0.00 | 5,600.00 |
| Kubernetes Engine | 3,100.00 | 0.00 | 3,100.00 |
| BigQuery | 2,450.00 | 0.00 | 2,450.00 |

Reading it: one vCPU-hour effectively cost 0.023 after committed use credits and fees, 26% below list.
Disk has no discount here, so its unit cost equals list. Unit-hours = average allocated × 24 × 31 days
(1,301.2 vCPUs × 744 h ≈ 968,093 vCPU-hours).
