# Network Design & Segmentation — CloudPulse

![Network Segmentation and Defense-in-Depth](diagrams/network-and-security.png)

## 1. VPC & Subnet Addressing Plan (`10.10.0.0/16`)

CloudPulse provisions a `/16` VPC (`65,536` IPv4 addresses) segmented into **three security tiers across two Availability Zones**. Each subnet uses a `/24` CIDR block (`251` usable host IPs after the 5 AWS-reserved addresses), leaving ample non-overlapping address space for future AZ expansion (`10.10.3.0/24`, `10.10.13.0/24`, `10.10.23.0/24`) or peering/Transit Gateway integration.

| Tier | Subnet Name | AZ | CIDR Block | Usable IPs | Public IP on Launch | Hosted Resources |
|---|---|---|---|---|---|---|
| **Public** | `cloudpulse-prod-public-a` | AZ A | `10.10.1.0/24` | 251 | `false` | ALB ENIs, NAT Gateway A |
| **Public** | `cloudpulse-prod-public-b` | AZ B | `10.10.2.0/24` | 251 | `false` | ALB ENIs, NAT Gateway B |
| **Private App** | `cloudpulse-prod-app-private-a` | AZ A | `10.10.11.0/24` | 251 | `false` | EC2 Auto Scaling Instances |
| **Private App** | `cloudpulse-prod-app-private-b` | AZ B | `10.10.12.0/24` | 251 | `false` | EC2 Auto Scaling Instances |
| **Isolated Data** | `cloudpulse-prod-data-isolated-a` | AZ A | `10.10.21.0/24` | 251 | `false` | RDS PostgreSQL Primary |
| **Isolated Data** | `cloudpulse-prod-data-isolated-b` | AZ B | `10.10.22.0/24` | 251 | `false` | RDS PostgreSQL Standby |

> **Why `MapPublicIpOnLaunch: false` even on Public Subnets?**  
> Only managed edge resources that explicitly require public Elastic IPs (ALB and NAT Gateways) obtain public addresses. Accidental EC2 launches in public subnets never receive public IPv4 addresses by default.

---

## 2. Route Table Architecture

Each tier uses explicit route table associations rather than relying on the VPC main route table:

| Route Table | Associated Subnets | Destination | Target | Purpose |
|---|---|---|---|---|
| `public-rt` | `public-a`, `public-b` | `10.10.0.0/16` | `local` | Intra-VPC communication |
| `public-rt` | `public-a`, `public-b` | `0.0.0.0/0` | `igw-*` | Internet ingress/egress for ALB & NAT |
| `app-rt-a` | `app-private-a` | `10.10.0.0/16` | `local` | Intra-VPC communication |
| `app-rt-a` | `app-private-a` | `pl-xxxxxxxx` (S3 prefix list) | `vpce-*` (S3 Gateway) | Free private traffic to Amazon S3 |
| `app-rt-a` | `app-private-a` | `0.0.0.0/0` | `nat-a` | AZ-local outbound internet egress |
| `app-rt-b` | `app-private-b` | `10.10.0.0/16` | `local` | Intra-VPC communication |
| `app-rt-b` | `app-private-b` | `pl-xxxxxxxx` (S3 prefix list) | `vpce-*` (S3 Gateway) | Free private traffic to Amazon S3 |
| `app-rt-b` | `app-private-b` | `0.0.0.0/0` | `nat-b` *(or `nat-a` in dev)* | AZ-local outbound internet egress |
| `data-isolated-rt` | `data-isolated-a`, `data-isolated-b` | `10.10.0.0/16` | `local` | **Strictly isolated** — zero route to IGW or NAT |

### High-Availability NAT vs. Cost-Optimized Dev Mode
- In **Production** (`HighAvailabilityNat: true`), each private application subnet routes outbound traffic through the NAT Gateway in its **own** Availability Zone, eliminating cross-AZ data transfer fees and preventing a single AZ outage from disrupting outbound SSM, Secrets Manager, or package connectivity in the surviving AZ.
- In **Dev/Sandbox** (`HighAvailabilityNat: false`), `app-rt-b` shares `nat-a`, cutting hourly NAT Gateway costs in half.

---

## 3. Stateful Security Group Chaining Matrix

Security groups enforce **identity-based (SG-to-SG) chaining** rather than broad CIDR ranges, ensuring that only verified compute resources can traverse tiers:

| Security Group | Direction | Protocol & Port | Source / Destination | Justification |
|---|---|---|---|---|
| **`sg-alb`** | Inbound | TCP `80`, `443` | `0.0.0.0/0` | Public HTTP/HTTPS entry (protected by AWS WAFv2) |
| **`sg-alb`** | Outbound | TCP `8000` | **`sg-app`** | Forward traffic strictly to private Gunicorn targets |
| **`sg-app`** | Inbound | TCP `8000` | **`sg-alb`** | Rejects all direct internet/VPC traffic; **no TCP 22 (SSH)** |
| **`sg-app`** | Outbound | TCP `5432` | **`sg-db`** | PostgreSQL TLS queries to RDS Multi-AZ |
| **`sg-app`** | Outbound | TCP `443`, `80` | `0.0.0.0/0` | SSM Session Manager, Secrets Manager, CloudWatch, OS updates |
| **`sg-db`** | Inbound | TCP `5432` | **`sg-app`** | Accepts database connections strictly from EC2 app tier |
| **`sg-db`** | Outbound | *(None needed)* | *(Stateful return)* | RDS never initiates outbound connections |

---

## 4. Stateless Network ACL (NACL) Rules

Tier-specific NACLs provide a stateless second layer of perimeter defense at the subnet boundary, including explicit ephemeral return paths (`1024–65535`):

### Public NACL (`10.10.1.0/24`, `10.10.2.0/24`)
| Direction | Rule # | Protocol | Port Range | CIDR | Action | Purpose |
|---|---|---|---|---|---|---|
| Inbound | 100 / 110 | TCP | `80`, `443` | `0.0.0.0/0` | ALLOW | Client web/API requests |
| Inbound | 120 | TCP | `1024–65535` | `0.0.0.0/0` | ALLOW | Return traffic for NAT & ALB→Target |
| Outbound | 100 / 110 | TCP | `80`, `443` | `0.0.0.0/0` | ALLOW | NAT outbound internet requests |
| Outbound | 120 | TCP | `8000` | `10.10.0.0/16` | ALLOW | ALB forwarding to private EC2 app tier |
| Outbound | 130 | TCP | `1024–65535` | `0.0.0.0/0` | ALLOW | Return traffic to public clients |

### Application NACL (`10.10.11.0/24`, `10.10.12.0/24`)
| Direction | Rule # | Protocol | Port Range | CIDR | Action | Purpose |
|---|---|---|---|---|---|---|
| Inbound | 100 / 110 | TCP | `8000` | `10.10.1.0/24`, `10.10.2.0/24` | ALLOW | Requests exclusively from public ALB subnets |
| Inbound | 120 | TCP | `1024–65535` | `0.0.0.0/0` | ALLOW | Return traffic from RDS, S3 Endpoint, and NAT |
| Outbound | 100 / 110 | TCP | `443`, `80` | `0.0.0.0/0` | ALLOW | SSM, Secrets Manager, S3, CloudWatch, DNF repos |
| Outbound | 120 / 130 | TCP | `5432` | `10.10.21.0/24`, `10.10.22.0/24` | ALLOW | PostgreSQL traffic to isolated data subnets |
| Outbound | 140 | TCP | `1024–65535` | `10.10.0.0/16` | ALLOW | Return HTTP responses back to ALB |

### Isolated Data NACL (`10.10.21.0/24`, `10.10.22.0/24`)
| Direction | Rule # | Protocol | Port Range | CIDR | Action | Purpose |
|---|---|---|---|---|---|---|
| Inbound | 100 / 110 | TCP | `5432` | `10.10.11.0/24`, `10.10.12.0/24` | ALLOW | PostgreSQL queries strictly from app subnets |
| Inbound | 120 / 130 | TCP | `1024–65535` | `10.10.21.0/24`, `10.10.22.0/24` | ALLOW | Intra-tier RDS Multi-AZ replication |
| Outbound | 100 / 110 | TCP | `1024–65535` | `10.10.11.0/24`, `10.10.12.0/24` | ALLOW | Ephemeral return packets to app tier |
| Outbound | 120 / 130 | TCP | `1024–65535` | `10.10.21.0/24`, `10.10.22.0/24` | ALLOW | Intra-tier RDS Multi-AZ replication |

---

## 5. Network Observability

- **VPC Flow Logs (`VpcFlowLog`)** capture `ALL` accepted and rejected IP traffic across all VPC ENIs and deliver logs to CloudWatch Logs (`/aws/vpc/cloudpulse-<env>-flow-logs`) with configurable retention (`7`–`90` days) for security forensics and troubleshooting NACL/SG drops.
