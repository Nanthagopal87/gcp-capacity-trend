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
