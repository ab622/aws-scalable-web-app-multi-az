# Architecture Decision Records (ADRs) — CloudPulse

This document records the core engineering decisions, evaluated alternatives, and explicit trade-offs behind the CloudPulse architecture.

---

## ADR-01: Five Layered CloudFormation Stacks vs. Single Monolithic Template

- **Decision**: Separate infrastructure into 5 layered stacks (`01-network`, `02-database`, `03-static-cdn`, `04-compute-and-alb`, `05-observability`) wired via CloudFormation `Export` / `Fn::ImportValue`.
- **Alternatives Considered**:
  1. Single 1,000+ line template (simple deploy, high blast radius, harder to read/diff).
  2. CloudFormation Nested Stacks (requires an extra S3 template staging bucket before first deploy).
- **Rationale**: Layered stacks match real-world change cadence—network and database tiers change rarely, while compute and observability iterate frequently. Blast radius is isolated and templates remain concise and easy to audit with `cfn-lint`.
- **Trade-off**: Cross-stack `Export` values lock deletion order (must tear down `05 → 04 → 03 → 02 → 01`), handled cleanly by `scripts/destroy.sh`.

---

## ADR-02: Dual NAT Gateways (1 per AZ) in Production with Dev Toggle

- **Decision**: Default to one NAT Gateway per AZ (`HighAvailabilityNat: true`) in `prod.json`, while supporting a single shared NAT Gateway (`HighAvailabilityNat: false`) in `dev.json`.
- **Rationale**: In production, a single NAT Gateway in AZ A creates a zonal single point of failure for private EC2 instances in AZ B (breaking SSM Session Manager, Secrets Manager calls, and package downloads if AZ A fails) and incurs cross-AZ data transfer charges (`$0.01/GB` each way).
- **Trade-off**: Adds `~$32.85/month` for the second NAT Gateway in production; mitigated in non-production environments via the parameter toggle and an **S3 Gateway VPC Endpoint** (`$0/hr`) that keeps S3 traffic off NAT entirely.

---

## ADR-03: Systems Manager Session Manager Instead of Bastion Host

- **Decision**: Eliminate bastion EC2 hosts, SSH key pairs, and inbound port `22` entirely; use AWS Systems Manager Session Manager.
- **Rationale**: Removes a continuously billed public EC2 instance, eliminates SSH brute-force attack surface, avoids PEM key distribution, and centralizes access control under IAM policies with full CloudTrail/CloudWatch session auditing.
- **Trade-off**: Private EC2 instances require outbound HTTPS (`443`) reachability to SSM endpoints (via NAT Gateway or VPC Interface Endpoints).

---

## ADR-04: CloudFront Origin Access Control (OAC) Over Legacy OAI

- **Decision**: Use `AWS::CloudFront::OriginAccessControl` (`SigV4`) to restrict S3 static bucket access exclusively to CloudFront.
- **Rationale**: AWS recommends OAC over legacy Origin Access Identity (OAI) because OAC supports SigV4 across all AWS Regions, SSE-KMS encrypted buckets, and dynamic HTTP methods.

---

## ADR-05: Amazon RDS for PostgreSQL 16 Multi-AZ Over Self-Managed DB on EC2

- **Decision**: Use managed RDS PostgreSQL 16 with `MultiAZ: true` and `ManageMasterUserPassword: true`.
- **Rationale**: Offloads OS patching, synchronous block-level replication across AZs, automatic DNS failover (~60–120 seconds), automated 7-day point-in-time recovery backups, and Secrets Manager credential lifecycle management.
- **Why not Aurora?** RDS PostgreSQL Multi-AZ (`db.t4g.small` / `db.t4g.micro`) fulfills the project brief's Multi-AZ failover requirement at roughly half the baseline hourly cost of a 2-node Aurora cluster for small-to-medium workloads.

---

## ADR-06: Combined Target Tracking + Step Scaling Policies

- **Decision**: Pair a `TargetTrackingScaling` policy (50% average CPU) with a `StepScaling` policy driven by a CloudWatch alarm on `ALB RequestCountPerTarget`.
- **Rationale**: CPU target tracking handles gradual organic traffic growth smoothly, while step scaling responds aggressively (`+1` or `+2` instances based on breach magnitude) to sudden Layer 7 request bursts before CPU saturates.

---

## ADR-07: Route 53 Alias Record with Decoupled Health Check

- **Decision**: Configure `AppDnsAliasRecord` as an `A` Alias record with `EvaluateTargetHealth: true`, alongside a standalone `AWS::Route53::HealthCheck` probing `/health`.
- **Rationale**: Route 53 does not allow attaching `HealthCheckId` directly to a Simple Routing Alias record (`EvaluateTargetHealth: true` natively evaluates ALB target group health). Keeping the Route 53 Health Check decoupled ensures 100% valid CloudFormation deployment while providing external global endpoint probes and latency metrics.

---

## ADR-08: Dual Infrastructure as Code (Layered CloudFormation + Modular Terraform)

- **Decision**: Maintain **1:1 architectural parity** across two production IaC implementations: 5 layered AWS CloudFormation templates (`infra/stacks/`) and a 5-module Terraform composition (`infra/terraform/`).
- **Rationale**:
  - **AWS CloudFormation** aligns natively with AWS SAA-C03, requires zero external state storage, and integrates directly with AWS StackSets and drift detection.
  - **Terraform** is the industry standard for multi-environment modular infrastructure, offering declarative `terraform plan` previews, strict variable validation blocks, clean module boundaries (`network`, `database`, `static_cdn`, `compute_alb`, `observability`), and S3 native state locking (`use_lockfile = true`).
- **Trade-off**: Maintaining two IaC engines requires disciplined parity; automated CI checks (`.github/workflows/validate.yml`) and `./scripts/validate.sh` continuously verify both CloudFormation (`cfn-lint` + Export/Import checks) and Terraform (`terraform fmt -check` + `terraform validate`).
