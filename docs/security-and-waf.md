# Security Architecture & AWS WAF Controls — CloudPulse

CloudPulse applies **defense-in-depth** aligned with the **AWS Well-Architected Security Pillar**, enforcing layered controls from the global edge down to the database engine.

---

## 1. Edge & Perimeter Protection (AWS WAFv2 + ALB + CloudFront)

### AWS WAFv2 Regional Web ACL (`04-compute-and-alb.yaml`)
Attached directly to the internet-facing ALB, evaluating every HTTP/HTTPS request before it reaches compute capacity:

| Priority | Rule Name | Rule Type | OWASP Top 10 / Threat Mitigated | Action |
|---|---|---|---|---|
| **10** | `AWSManagedRulesCommonRuleSet` | AWS Managed | A03 (XSS), A01 (Path Traversal), LFI/RFI, Size Restrictions | Block |
| **20** | `AWSManagedRulesSQLiRuleSet` | AWS Managed | A03 (SQL Injection in query strings, headers, cookies, body) | Block |
| **30** | `AWSManagedRulesKnownBadInputsRuleSet` | AWS Managed | A06 / A10 (Log4Shell, SSRF, localhost host-header exploits) | Block |
| **40** | `AWSManagedRulesAmazonIpReputationList` | AWS Managed | Known botnets, command-and-control IPs, automated scanners | Block |
| **50** | `RateLimitPerSourceIP` | Rate-Based | Volumetric L7 floods & brute-force scraping (`1,500 req / 5 min / IP`) | Block |

### ALB Layer 7 Hardening
- **Invalid Header Dropping**: `routing.http.drop_invalid_header_fields.enabled = true` mitigates HTTP request smuggling.
- **Explicit Admin Path Blocking**: Listener rule at Priority `10` intercepts `/admin` and `/admin/*` and returns a deterministic `403 Forbidden` JSON fixed response directly at the ALB without waking EC2 targets.
- **Strict TLS 1.3 Policy**: When an ACM `CertificateArn` is supplied, Port `80` issues a permanent `301` redirect to Port `443` configured with `ELBSecurityPolicy-TLS13-1-2-2021-06`.

### CloudFront + Private S3 Static Origin (`03-static-cdn.yaml`)
- **Origin Access Control (OAC)** signs every S3 `GetObject` request using `SigV4`.
- **S3 Block Public Access** blocks all 4 public ACL/policy settings; `BucketOwnerEnforced` disables legacy S3 ACLs.
- **Bucket Policy Conditions**:
  1. Allows `cloudfront.amazonaws.com` `s3:GetObject` **only** when `AWS:SourceArn` matches the exact CloudFront distribution ARN.
  2. Explicitly **denies** any S3 API request where `aws:SecureTransport` is `false`.
- **Response Headers Policy** injects `Strict-Transport-Security` (HSTS 1 year + subdomains), `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, and `X-XSS-Protection`.

---

## 2. Compute & Identity Hardening (`04-compute-and-alb.yaml`)

| Control | Implementation | Security Benefit |
|---|---|---|
| **Zero SSH / Zero Bastion** | No EC2 KeyPair created; no TCP 22 rule in any SG or NACL. Operators connect exclusively via **AWS Systems Manager Session Manager**. | Eliminates exposed SSH ports, bastion patching overhead, and static PEM key leakage; sessions are governed by IAM and auditable via CloudTrail/CloudWatch. |
| **IMDSv2 Enforced** | `HttpTokens: required`, `HttpPutResponseHopLimit: 1` in Launch Template. | Prevents SSRF attacks from exfiltrating temporary IAM credentials from `169.254.169.254`. |
| **Encrypted EBS Root Volumes** | `gp3` 20 GiB root volumes with `Encrypted: true`. | Protects OS files, logs, and temporary data at rest. |
| **Least-Privilege EC2 Role** | `AmazonSSMManagedInstanceCore`, `CloudWatchAgentServerPolicy`, and an inline policy scoped strictly to `secretsmanager:GetSecretValue` on the **exact** RDS secret ARN and `s3:GetObject` on `releases/*`. | Minimizes blast radius if an application process is compromised. |

---

## 3. Data Tier Protection (`02-database.yaml`)

- **Network Isolation**: Placed in isolated database subnets (`10.10.21.0/24`, `10.10.22.0/24`) with `PubliclyAccessible: false` and a route table containing **only** the `local` VPC route.
- **Encryption at Rest**: `StorageEncrypted: true` encrypts database volumes, automated backups, and Multi-AZ standby replicas.
- **Encryption in Transit**: Custom PostgreSQL 16 Parameter Group sets `rds.force_ssl = 1`, and the Python application connects with `sslmode="require"`.
- **Zero Hardcoded Credentials**: `ManageMasterUserPassword: true` delegates master password generation, secure storage, and lifecycle management to **AWS Secrets Manager**. No password exists in CloudFormation templates, parameter files, or Git history.
- **SNS Topic Encryption**: Operational alerting SNS topic enables server-side encryption via `alias/aws/sns`.

---

## 4. Production Security Extensions (Beyond Lab Scope)

For regulated enterprise workloads, the following enhancements plug cleanly into this baseline:
- Customer-Managed KMS Keys (`AWS::KMS::Key`) with automatic annual key rotation for RDS, EBS, S3, CloudWatch Logs, and SNS.
- AWS Secrets Manager automated 30-day secret rotation using an RDS rotation Lambda function.
- VPC Interface Endpoints (`ssm`, `ssmmessages`, `ec2messages`, `secretsmanager`) to keep AWS API calls completely off NAT Gateways.
- AWS CloudTrail organization trail, AWS GuardDuty, AWS Config compliance rules, and AWS Security Hub.
