# CloudPulse — Production-Grade Multi-AZ Scalable Web Application on AWS

> **AWS Solutions Architect – Associate (`SAA-C03`) Graduation Project · Project 1**  
> **Architecture Pattern**: Multi-AZ 3-Tier EC2-Based Web Application · **Dual IaC**: Layered AWS CloudFormation (`cfn-lint` verified) + Modular Terraform (`HCL`)

CloudPulse is a reference production-grade AWS architecture hosting a stateless **Service Health & Incident Status Portal** (`Flask` + `Gunicorn`) inside private subnets across two Availability Zones. It combines **AWS WAFv2**, an internet-facing **Application Load Balancer (ALB)** with Layer 7 routing rules, **EC2 Auto Scaling** (Target Tracking + Step Scaling), **Amazon RDS for PostgreSQL 16 Multi-AZ**, **Amazon CloudFront + Private S3 (OAC)** for global static asset caching, **AWS Systems Manager Session Manager** for bastion-free operations, and **Amazon CloudWatch + SNS** for full-stack observability.

---

## Solution Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/architecture-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/diagrams/architecture.png">
  <img alt="CloudPulse Multi-AZ AWS Solution Architecture" src="docs/diagrams/architecture.png">
</picture>

- Interactive self-contained HTML diagram: [docs/diagrams/architecture.html](docs/diagrams/architecture.html)
- High-resolution renders: [Light PNG](docs/diagrams/architecture.png) · [Dark PNG](docs/diagrams/architecture-dark.png)

### Network Segmentation & Defense-in-Depth

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/network-and-security-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/diagrams/network-and-security.png">
  <img alt="CloudPulse Network Segmentation and Defense-in-Depth" src="docs/diagrams/network-and-security.png">
</picture>

- Interactive self-contained HTML diagram: [docs/diagrams/network-and-security.html](docs/diagrams/network-and-security.html)
- Full CIDR, Route Table, Security Group, and NACL tables: [docs/network-design.md](docs/network-design.md)

---

## Architecture Highlights & Request Flow

1. **Global Static Delivery (`CloudFront → Private S3 via OAC`)**: Browser requests for `styles.css` and `app.js` terminate at **Amazon CloudFront** edge locations (`HTTP/2 & HTTP/3`, `CachingOptimized`, strict `HSTS` & security headers). CloudFront authenticates to the private S3 bucket using **Origin Access Control (`SigV4`)**; direct S3 access and non-TLS requests are explicitly denied.
2. **DNS & Edge Security (`Route 53 → AWS WAFv2 → ALB`)**: Optional **Route 53** `A` Alias record (`EvaluateTargetHealth: true`) resolves the application hostname to the Multi-AZ **ALB**, paired with a Route 53 `/health` endpoint check. **AWS WAFv2** evaluates 4 AWS Managed OWASP rule groups (`Common`, `SQLi`, `KnownBadInputs`, `IPReputation`) plus a `1,500 req / 5 min / IP` rate-limiting rule before forwarding traffic.
3. **Layer 7 Load Balancing (`ALB Listener Rules`)**:
   - Port `80` issues a `301` redirect to HTTPS (TLS 1.3) when an ACM certificate is attached.
   - `/admin*` is explicitly blocked at the ALB perimeter with a `403 Forbidden` fixed JSON response.
   - `/api/*` and `/` forward to healthy private EC2 targets checked every 15s on `/health`.
4. **Stateless Private Compute (`EC2 + Auto Scaling`)**: Amazon Linux 2023 instances run inside private application subnets (`10.10.11.0/24`, `10.10.12.0/24`) with **IMDSv2 enforced**, encrypted `gp3` volumes, and zero public IPs. The ASG spans both AZs (`Min: 2`, `Desired: 2`, `Max: 6`) with both **Target Tracking (50% Avg CPU)** and **Step Scaling (ALB RequestCountPerTarget spikes)**. Outbound internet access routes through AZ-local **NAT Gateways**, while S3 traffic stays private and free over an **S3 Gateway VPC Endpoint**.
5. **Isolated Multi-AZ Data Layer (`RDS PostgreSQL 16`)**: Placed in isolated database subnets (`10.10.21.0/24`, `10.10.22.0/24`) with **no route to IGW or NAT**. Uses synchronous Multi-AZ standby replication with automatic failover, `StorageEncrypted: true`, `rds.force_ssl = 1`, 7-day automated backups, and **RDS-managed Secrets Manager credentials** (`ManageMasterUserPassword: true`).
6. **Bastion-Free Operations & Observability (`SSM + CloudWatch + SNS`)**: Zero SSH port `22`, zero EC2 key pairs, and zero bastion hosts—operators connect exclusively via **Systems Manager Session Manager** governed by IAM. A 6-widget **CloudWatch Dashboard**, 7 alarms, **VPC Flow Logs**, and an encrypted **SNS Topic** provide real-time monitoring and incident alerting.

---

## AWS Well-Architected Framework Alignment

| Pillar | Key Architectural Controls Implemented in CloudPulse |
|---|---|
| **Operational Excellence** | Dual Infrastructure as Code: 5-layer CloudFormation (`infra/stacks/`) + 5-module Terraform (`infra/terraform/`), GitHub Actions CI + local validation (`scripts/validate.sh`), idempotent deploy/verify/destroy scripts, bastion-free SSM Session Manager, 6-widget CloudWatch Operations Dashboard. |
| **Security** | AWS WAFv2 OWASP Top 10 + rate limiting, CloudFront OAC + S3 Block Public Access + TLS-only bucket policy, ALB `/admin` 403 rule, strict SG-to-SG chaining (`sg-alb → sg-app → sg-db`), tier NACLs, IMDSv2 required, encrypted EBS/RDS/SNS, RDS-managed Secrets Manager credentials, `rds.force_ssl=1`, VPC Flow Logs. |
| **Reliability** | Multi-AZ subnets across 2 AZs, Dual NAT Gateways (AZ-independent egress), Multi-AZ ALB + Auto Scaling (`ELB` health checks), RDS PostgreSQL Multi-AZ synchronous replication with automated failover and 7-day automated backups. |
| **Performance Efficiency** | CloudFront edge caching (`HTTP/2 & HTTP/3`, compression), combined CPU Target Tracking + Request-Burst Step Scaling, AWS Graviton `db.t4g` RDS instances, `gp3` storage volumes, S3 Gateway VPC Endpoint for low-latency private S3 access. |
| **Cost Optimization** | Free S3 Gateway VPC Endpoint avoiding NAT data fees, `PriceClass_100` CloudFront distribution, S3 noncurrent version lifecycle expiration (30 days), bounded CloudWatch Log retention, `HighAvailabilityNat` parameter toggle for `dev` vs. `prod` environments. |
| **Sustainability** | Auto Scaling scales capacity down during idle periods (`StepScaleIn` + Target Tracking), Graviton-based `db.t4g` database compute, right-sized `t3` instances, and CloudFront edge caching minimizing redundant origin compute. |

---

## Network & Subnet Topology Summary

| Tier | AZ A CIDR | AZ B CIDR | Route Table Target | Hosted Components |
|---|---|---|---|---|
| **Public** | `10.10.1.0/24` | `10.10.2.0/24` | Internet Gateway (`igw`) | ALB ENIs, NAT Gateways A & B |
| **Private App** | `10.10.11.0/24` | `10.10.12.0/24` | AZ-local NAT GW + S3 Gateway Endpoint | EC2 Auto Scaling Instances (`:8000`) |
| **Isolated Data** | `10.10.21.0/24` | `10.10.22.0/24` | `local` VPC route **only** | RDS PostgreSQL 16 Multi-AZ (`:5432`) |

See [docs/network-design.md](docs/network-design.md) for the complete Security Group chaining matrix and stateless NACL rule tables.

---

## Repository Structure

```text
.
├── README.md                              # Complete architecture & engineering documentation (English)
├── README.ar.md                           # Concise Arabic project overview
├── LICENSE                                # MIT License
├── app/                                   # CloudPulse stateless Python web application
│   ├── app.py                             # Flask routes (/, /health, /api/v1/status, /api/v1/incidents) + IMDSv2
│   ├── db.py                              # PostgreSQL + Secrets Manager repository (with SQLite local/test mode)
│   ├── requirements.txt                   # Production dependencies (Flask, Gunicorn, boto3, psycopg2-binary)
│   ├── static/
│   │   ├── styles.css                     # Responsive status dashboard stylesheet (served via CloudFront/S3)
│   │   └── app.js                         # Interactive client for status refresh & incident submission
│   └── tests/
│       └── test_app.py                    # Automated unit test suite (5 passing test cases)
├── .github/workflows/
│   └── validate.yml                       # Automated CI (cfn-lint, Terraform fmt/validate, Python unit tests)
├── docs/                                  # Deep-dive architectural documentation & diagrams
│   ├── deliverables/
│   │   ├── CloudPulse-Architecture-Report.pdf        # 7-page Executive Technical Architecture Report (PDF + diagrams)
│   │   ├── CloudPulse-Architecture-Presentation.pdf  # 12-slide Executive Presentation Deck (PDF + diagrams)
│   │   └── CloudPulse-Architecture-Presentation.pptx # Editable 12-slide PowerPoint Deck (with diagrams & speaker notes)
│   ├── diagrams/
│   │   ├── architecture.png               # Full AWS solution architecture (Light)
│   │   ├── architecture-dark.png          # Full AWS solution architecture (Dark)
│   │   ├── architecture.html              # Interactive self-contained HTML architecture diagram
│   │   ├── network-and-security.png       # Network segmentation & defense-in-depth (Light)
│   │   ├── network-and-security-dark.png  # Network segmentation & defense-in-depth (Dark)
│   │   └── network-and-security.html      # Interactive self-contained HTML security diagram
│   ├── architecture-decisions.md          # 8 Architecture Decision Records (ADRs)
│   ├── network-design.md                  # VPC CIDR plan, Route Tables, SG Chaining, & NACL Rules
│   ├── security-and-waf.md                # Defense-in-depth controls & OWASP Top 10 WAF mapping
│   ├── cost-estimation.md                 # Monthly AWS pricing comparison (Prod vs. Dev) & optimization
│   └── deployment-and-validation.md       # Local validation, live deploy runbook (CFN + TF), failover drills & cleanup
├── infra/                                 # Dual Infrastructure as Code (CloudFormation + Terraform)
│   ├── stacks/                            # 5 Layered AWS CloudFormation templates
│   │   ├── 01-network.yaml                # VPC, 6 Subnets, IGW, NAT GWs, S3 Endpoint, Flow Logs, SGs, NACLs
│   │   ├── 02-database.yaml               # RDS PostgreSQL 16 Multi-AZ, Parameter Group, Secrets Manager
│   │   ├── 03-static-cdn.yaml             # Private S3 Bucket, CloudFront OAC, Security Headers, CDN
│   │   ├── 04-compute-and-alb.yaml        # WAFv2, ALB + L7 Rules, Launch Template, ASG, Scaling, Route 53
│   │   └── 05-observability.yaml          # SNS Alerts, 7 CloudWatch Alarms, 6-Widget Operations Dashboard
│   ├── parameters/
│   │   ├── prod.json                      # CloudFormation Production HA configuration
│   │   └── dev.json                       # CloudFormation Cost-reduced Dev/Lab configuration
│   └── terraform/                         # Modular Terraform (1:1 parity with CloudFormation layers)
│       ├── versions.tf                    # Terraform >= 1.6, AWS Provider ~> 5.70, S3 remote state template
│       ├── providers.tf                   # AWS Provider & default_tags
│       ├── variables.tf                   # Validated root input variables
│       ├── main.tf                        # Root 5-module composition
│       ├── outputs.tf                     # ALB, CloudFront, S3, RDS, ASG, Dashboard & SNS outputs
│       ├── environments/
│       │   ├── prod.tfvars                # Terraform Production HA configuration
│       │   └── dev.tfvars                 # Terraform Cost-reduced Dev/Lab configuration
│       └── modules/                       # 5 reusable modules (network, database, static_cdn, compute_alb, observability)
└── scripts/                               # Lifecycle automation scripts
    ├── validate.sh                        # Local validation (JSON + CFN + Terraform + Unit Tests)
    ├── deploy.sh                          # CloudFormation 5-stack deployment + S3 sync + CloudFront invalidation
    ├── deploy-tf.sh                       # Terraform modular deployment + S3 sync + CloudFront invalidation
    ├── verify.sh                          # Post-deployment smoke & security checks
    ├── destroy.sh                         # Safe CloudFormation reverse-order teardown
    └── destroy-tf.sh                      # Safe Terraform teardown & versioned S3 bucket cleanup
```

---

## Learning Outcomes Traceability

| Project Brief Requirement | Implementation Location (CloudFormation + Terraform) |
|---|---|
| Design VPCs with public/private subnets, route tables & NAT Gateways | [01-network.yaml](infra/stacks/01-network.yaml) · [modules/network](infra/terraform/modules/network/main.tf) · [network-design.md](docs/network-design.md) |
| Build highly available architectures across multiple Availability Zones | Multi-AZ ALB, Dual NAT GWs, 2-AZ ASG, RDS Multi-AZ ([stacks](infra/stacks/) & [terraform](infra/terraform/modules/)) |
| Configure ALB listener rules and target group health checks | `AppTargetGroup` (`/health`), `/admin*` `403`, `/api/*` in [04-compute-and-alb.yaml](infra/stacks/04-compute-and-alb.yaml) & [modules/compute_alb](infra/terraform/modules/compute_alb/main.tf) |
| Implement Auto Scaling with target tracking and step scaling policies | CPU Target Tracking (50%) + Request-Burst Step Scaling in [04](infra/stacks/04-compute-and-alb.yaml), [05](infra/stacks/05-observability.yaml) & [compute_alb](infra/terraform/modules/compute_alb/main.tf) / [observability](infra/terraform/modules/observability/main.tf) |
| Secure applications with WAF, Security Groups, NACLs & private subnets | WAFv2 OWASP Top 10 + Rate Limit, SG chaining, tier NACLs in [01](infra/stacks/01-network.yaml), [04](infra/stacks/04-compute-and-alb.yaml) & [terraform](infra/terraform/modules/) · [security-and-waf.md](docs/security-and-waf.md) |
| Use Systems Manager Session Manager as a bastion-free access alternative | `AmazonSSMManagedInstanceCore`, zero SSH/KeyPair in [04-compute-and-alb.yaml](infra/stacks/04-compute-and-alb.yaml) & [modules/compute_alb](infra/terraform/modules/compute_alb/main.tf) |
| Cache static assets via CloudFront with private S3 origin | CloudFront OAC + Security Headers in [03-static-cdn.yaml](infra/stacks/03-static-cdn.yaml) & [modules/static_cdn](infra/terraform/modules/static_cdn/main.tf) |
| Monitor & alert via CloudWatch Dashboards, Alarms & SNS | 6-widget Dashboard, 7 alarms, encrypted SNS Topic in [05-observability.yaml](infra/stacks/05-observability.yaml) & [modules/observability](infra/terraform/modules/observability/main.tf) |
| Configure Route 53 Alias record & health checks | Alias `A` record (`EvaluateTargetHealth: true`) + `/health` check in [04-compute-and-alb.yaml](infra/stacks/04-compute-and-alb.yaml) & [modules/compute_alb](infra/terraform/modules/compute_alb/main.tf) |

---

## Quick Start

### 1. Validate Locally (No AWS Account Required)

```bash
./scripts/validate.sh
```

> All 5 CloudFormation templates in this repository have been statically validated with `cfn-lint -c I` (**0 errors, 0 warnings, 0 informational findings**), cross-stack `Export`/`Fn::ImportValue` links verified (`26` exports / `22` imports), and all `5` application unit tests verified locally.

### 2. Deploy to an AWS Account

> **Billing Notice**: This reference deliverable has been verified without leaving live resources running on AWS. Deploying to an AWS account provisions billable services (~`$195/mo` full Prod HA, ~`$100/mo` Dev, or `<$0.60` for a 2-hour live demo). Review [docs/cost-estimation.md](docs/cost-estimation.md) before deploying.

#### Option A — AWS CloudFormation (5 Layered Stacks)
```bash
# Deploy all 5 layers in order
./scripts/deploy.sh --env prod --region us-east-1 --alert-email ops@example.com

# Run post-deployment smoke & security verification
./scripts/verify.sh prod us-east-1

# Tear down all resources cleanly to stop billing
./scripts/destroy.sh prod us-east-1
```

#### Option B — Terraform (5 Modular Layers)
```bash
# Automated deploy (provisions infrastructure, uploads static assets & app bundle, invalidates CDN)
./scripts/deploy-tf.sh --env prod --region us-east-1 --alert-email ops@example.com

# Or run Terraform directly
cd infra/terraform
terraform init
terraform plan -var-file=environments/prod.tfvars

# Tear down all Terraform-managed resources cleanly
./scripts/destroy-tf.sh prod us-east-1
```

Full deployment instructions, custom domain HTTPS setup, and Multi-AZ failover drill steps are documented in [docs/deployment-and-validation.md](docs/deployment-and-validation.md).

---

## Deep-Dive Documentation & Deliverables

### Executive Report & Presentation
- **Technical Architecture Report (7 pages, AWS Diagrams + Cost Breakdown)**: [CloudPulse-Architecture-Report.pdf](docs/deliverables/CloudPulse-Architecture-Report.pdf)
- **Executive Presentation Deck (12 slides, AWS Diagrams + Cost Breakdown + Speaker Notes)**: [PDF](docs/deliverables/CloudPulse-Architecture-Presentation.pdf) · [Editable PPTX](docs/deliverables/CloudPulse-Architecture-Presentation.pptx)

### Technical Reference Guides
- [Network Design, CIDR Plan, SGs & NACLs](docs/network-design.md)
- [Security Controls & OWASP Top 10 WAF Mapping](docs/security-and-waf.md)
- [Architecture Decision Records (ADRs)](docs/architecture-decisions.md)
- [Monthly Cost Estimation & Optimization](docs/cost-estimation.md)
- [Deployment, Validation Checklist & Failover Runbook](docs/deployment-and-validation.md)
- [النسخة العربية المختصرة (Arabic Overview)](README.ar.md)

---

## License & References

- Released under the [MIT License](LICENSE).
- Built upon official AWS documentation: [AWS Well-Architected Framework](https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html), [Amazon VPC](https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html), [Elastic Load Balancing](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/introduction.html), [Amazon RDS Multi-AZ](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.html), [CloudFront OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html), [AWS WAF Managed Rules](https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups.html), and [AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html).
