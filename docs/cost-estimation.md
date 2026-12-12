# Cost Estimation & Optimization — CloudPulse

> **Note**: Pricing estimates below are based on standard `us-east-1` On-Demand rates (730 hours/month) for low-to-moderate traffic (~100 GB/month outbound data transfer) and are intended for architectural planning. Always confirm exact regional pricing with the [AWS Pricing Calculator](https://calculator.aws/).

---

## 1. Monthly Cost Comparison: Production HA vs. Dev Sandbox

| AWS Service | Production HA (`prod.json`) | Est. Prod / mo | Dev Sandbox (`dev.json`) | Est. Dev / mo |
|---|---|---|---|---|
| **NAT Gateways** | 2 × NAT GW (1 per AZ) + ~50 GB processed | ~$67.95 | 1 × Shared NAT GW + ~10 GB | ~$33.30 |
| **Amazon RDS (PostgreSQL 16)** | `db.t4g.small` Multi-AZ + 20 GiB `gp3` | ~$52.00 | `db.t4g.micro` Single-AZ + 20 GiB `gp3` | ~$14.80 |
| **Amazon EC2 (ASG Baseline)** | 2 × `t3.small` + 2 × 20 GiB `gp3` | ~$33.50 | 2 × `t3.micro` + 2 × 20 GiB `gp3` | ~$18.30 |
| **Application Load Balancer** | 1 × ALB + ~1 LCU average | ~$22.25 | 1 × ALB + minimal LCU | ~$18.00 |
| **AWS WAFv2** | 1 Web ACL (`$5`) + 5 rules (`$5`) + requests | ~$10.60 | 1 Web ACL + 5 rules | ~$10.10 |
| **CloudFront + Private S3** | `PriceClass_100` (within 1 TB Free Tier / low traffic) | ~$0.50 | `PriceClass_100` | ~$0.10 |
| **Secrets Manager** | 1 RDS-managed secret | ~$0.40 | 1 RDS-managed secret | ~$0.40 |
| **CloudWatch + VPC Flow Logs + SNS** | 1 Dashboard (`$3`) + 7 Alarms (`$0.70`) + Logs | ~$6.50 | 1 Dashboard + 7 Alarms + 7d Logs | ~$4.50 |
| **Route 53 (Optional)** | 1 Hosted Zone (`$0.50`) + 1 Health Check (`$0.50`) | ~$1.00 | *(Omitted without domain)* | $0.00 |
| **S3 Gateway VPC Endpoint** | Free AWS Gateway Endpoint | **$0.00** | Free AWS Gateway Endpoint | **$0.00** |
| **Total Estimated Monthly Cost** | **Full Multi-AZ High Availability** | **~$194.70 / mo** | **Cost-Reduced Dev / Lab** | **~$99.50 / mo** |

### Short-Lived Lab / Demo Cost (~2 Hours)
If deployed purely for a 2-hour live verification or demo video and then destroyed via `./scripts/destroy.sh`:
- Estimated total spend is **under `$0.60`** (prorated hourly billing for NAT, ALB, EC2, RDS, and WAF).

---

## 2. Built-In Cost Optimization Controls

1. **S3 Gateway VPC Endpoint (`$0/month`)**: Routes EC2-to-S3 release downloads and asset operations directly over the AWS private network, completely bypassing NAT Gateway `$0.045/GB` data processing fees.
2. **AWS Graviton RDS (`db.t4g`)**: Delivers up to ~20% better price-performance over comparable x86 `db.t3` database instances.
3. **CloudFront Static Caching (`PriceClass_100`)**: Offloads static CSS/JS requests from EC2 and ALB to edge locations, reducing both ALB LCU consumption and EC2 scaling events.
4. **S3 Lifecycle Policies**: Automatically expires noncurrent static asset versions after 30 days and aborts incomplete multipart uploads after 7 days.
5. **CloudWatch Log Retention**: Explicitly bounds VPC Flow Log retention (`7` days in dev, `30` days in prod) instead of defaulting to `Never Expire`.
6. **Production Savings Opportunities**:
   - Purchasing 1-Year Compute Savings Plans and RDS Reserved Instances reduces steady-state EC2 + RDS costs by **~30%–40%**.
   - Replacing NAT Gateways with AWS VPC Interface Endpoints only becomes cheaper when monthly NAT data processing exceeds ~1.5 TB (otherwise NAT Gateways remain more cost-effective than 4–5 Interface Endpoints at `$7.20/mo/AZ` each).
