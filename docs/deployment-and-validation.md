# Deployment, Validation & Failover Runbook — CloudPulse

> **Important Notice**: This repository is delivered as a **locally validated Dual-IaC (`AWS CloudFormation` + `Terraform`) reference architecture**. Deploying to an AWS account provisions billable resources (see [Cost Estimation](cost-estimation.md)). Always test in a sandbox/training account and run `./scripts/destroy.sh` (CloudFormation) or `./scripts/destroy-tf.sh` (Terraform) when finished.

---

## 1. Local Validation (No AWS Account Required)

Before touching any AWS account, verify parameter schemas, cross-stack Export/Import links, CloudFormation lint rules, Terraform formatting/validation, and application unit tests locally:

```bash
# Optional: create a clean virtual environment for cfn-lint & Flask tests
python3 -m venv .venv
source .venv/bin/activate
pip install cfn-lint -r app/requirements.txt

# Run the complete validation suite (CloudFormation + Terraform + Unit Tests)
./scripts/validate.sh
```

Expected result:
- `infra/parameters/dev.json` & `prod.json` parse cleanly.
- All `26` CloudFormation Exports and `22` cross-stack `Fn::ImportValue` references match.
- `cfn-lint -c I -- infra/stacks/*.yaml` passes with **0 errors, 0 warnings, 0 info findings**.
- `terraform fmt -check -recursive infra/terraform` & `terraform validate` pass cleanly.
- All `5` unit tests in `app/tests/test_app.py` pass (`OK`).

### Run the Application Locally (SQLite Mode)

```bash
DB_BACKEND=sqlite DISABLE_IMDS=true python3 app/app.py
# Open http://localhost:8000 in your browser
```

---

## 2. Live Deployment on AWS

### Prerequisites
- **AWS CLI v2** configured (`aws sts get-caller-identity` succeeds).
- IAM permissions for CloudFormation, VPC/EC2, Auto Scaling, ELBv2, WAFv2, RDS, Secrets Manager, S3, CloudFront, IAM, SSM, CloudWatch, SNS, and optionally Route 53.
- At least 2 Availability Zones in the target Region (default: `us-east-1`).
- *(Optional)* A Route 53 Hosted Zone and an ACM certificate in the **same Region** as the ALB for HTTPS.

### Deploy (ALB HTTP Entry Point — No Custom Domain Required)

```bash
./scripts/deploy.sh --env prod --region us-east-1 --alert-email ops@example.com
```

### Deploy with Custom Domain & TLS 1.3 HTTPS

```bash
./scripts/deploy.sh \
  --env prod \
  --region us-east-1 \
  --domain status.example.com \
  --hosted-zone Z0123456789EXAMPLE \
  --cert-arn arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000 \
  --alert-email ops@example.com
```

### What `deploy.sh` Automates
1. Deploys `01-network.yaml` (VPC, 6 Subnets, NAT Gateways, S3 Endpoint, Flow Logs, SGs, NACLs).
2. Deploys `02-database.yaml` (RDS PostgreSQL 16 Multi-AZ + Secrets Manager credentials).
3. Deploys `03-static-cdn.yaml` (Private S3 bucket + CloudFront OAC + Security Headers).
4. Syncs `app/static/` and packages `releases/app.tar.gz` to the private S3 bucket.
5. Deploys `04-compute-and-alb.yaml` (WAFv2, ALB + Layer 7 rules, EC2 Launch Template, ASG, Route 53).
6. Deploys `05-observability.yaml` (SNS Topic, 7 CloudWatch Alarms, 6-widget Operations Dashboard) and invalidates CloudFront cache.

### Option B: Deploy with Terraform (Modular 5-Layer IaC)

```bash
# Automated deploy (provisions base layers, uploads static assets & app bundle to S3, then applies full stack)
./scripts/deploy-tf.sh --env prod --region us-east-1 --alert-email ops@example.com

# Or run Terraform directly (preview changes first)
cd infra/terraform
terraform init
terraform plan -var-file=environments/prod.tfvars
```

> For production teams, uncomment the `backend "s3"` block in `infra/terraform/versions.tf` to enable encrypted remote state storage with native S3 lockfiles (`use_lockfile = true`).

---

## 3. Post-Deployment Verification Checklist

Run the automated smoke test script once EC2 instances complete bootstrapping (~3–5 minutes):

```bash
./scripts/verify.sh prod us-east-1
```

Then validate each architectural objective in the AWS Console / CLI:

1. **Multi-AZ Placement**: Confirm ALB spans both public subnets (`10.10.1.0/24`, `10.10.2.0/24`) and ASG launches 1 EC2 instance in `app-private-a` and 1 in `app-private-b`.
2. **ALB Target Health**: In **EC2 → Target Groups → `cloudpulse-prod-tg`**, verify both targets report `healthy` on `/health`.
3. **Layer 7 Listener Rules**:
   - `GET /api/v1/status` returns `200 OK` JSON with live AZ metadata.
   - `GET /admin` returns `403 Forbidden` directly from the ALB fixed-response rule.
4. **Private Compute & Zero SSH**: Confirm EC2 instances have **no Public IPv4 address** and `sg-app` has **no port 22 inbound rule**.
5. **Bastion-Free SSM Session Manager**: Start a session via `aws ssm start-session --target <instance-id>` and verify `systemctl status cloudpulse`.
6. **CloudFront OAC & Private S3**: Confirm `https://<cloudfront-domain>/styles.css` returns `200 OK` with `Strict-Transport-Security`, while direct S3 object URL returns `403 Forbidden`.
7. **AWS WAFv2 Protection**: Test a benign SQLi probe (`/?id=1%20OR%201=1`) and confirm AWS WAF returns `403 Forbidden` and increments `BlockedRequests` in CloudWatch.
8. **RDS Multi-AZ Isolation & TLS**: Confirm RDS has `PubliclyAccessible = false`, `MultiAZ = true`, `StorageEncrypted = true`, and secrets stored in Secrets Manager.
9. **Controlled RDS Failover Drill**: Trigger **RDS → Actions → Reboot with failover**; observe the application automatically reconnecting to the same writer DNS endpoint after ~60–90 seconds with zero data loss.
10. **Auto Scaling Drill**: Generate controlled load or CPU stress via SSM (`stress-ng`) and observe the ASG scale out from 2 → 3+ instances, then scale back in once load subsides.
11. **Observability & Alerting**: Confirm your SNS email subscription and open the `cloudpulse-prod-operations` CloudWatch Dashboard to review all 6 live widgets.

---

## 4. Safe Teardown (Stop All Charges)

### CloudFormation Teardown
Delete all 5 stacks in reverse dependency order and empty the versioned S3 bucket:

```bash
./scripts/destroy.sh prod us-east-1
```

### Terraform Teardown
Empty the versioned S3 bucket and destroy all Terraform-managed resources:

```bash
./scripts/destroy-tf.sh prod us-east-1
```

> If `DeletionProtection` / `db_deletion_protection` was enabled on RDS (`prod.json` / `prod.tfvars`), disable deletion protection on the RDS instance first via `aws rds modify-db-instance --db-instance-identifier cloudpulse-prod-pg --no-deletion-protection --apply-immediately` before running teardown.
