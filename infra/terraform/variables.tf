# ==============================================================================
# Project, Region & Environment
# ==============================================================================
variable "project_name" {
  description = "Lowercase prefix applied to resource names and tags."
  type        = string
  default     = "cloudpulse"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project_name))
    error_message = "project_name must be 3-21 lowercase alphanumeric characters or hyphens starting with a letter."
  }
}

variable "environment" {
  description = "Deployment environment name (dev, staging, prod)."
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "aws_region" {
  description = "Target AWS Region for deployment (must have at least 2 Availability Zones)."
  type        = string
  default     = "us-east-1"
}

# ==============================================================================
# Layer 01 — Network & Perimeter
# ==============================================================================
variable "vpc_cidr" {
  description = "Primary IPv4 CIDR block for the VPC."
  type        = string
  default     = "10.10.0.0/16"
}

variable "public_subnet_a_cidr" {
  description = "Public subnet CIDR in Availability Zone A (ALB & NAT Gateway A)."
  type        = string
  default     = "10.10.1.0/24"
}

variable "public_subnet_b_cidr" {
  description = "Public subnet CIDR in Availability Zone B (ALB & NAT Gateway B)."
  type        = string
  default     = "10.10.2.0/24"
}

variable "app_subnet_a_cidr" {
  description = "Private application subnet CIDR in Availability Zone A (EC2 Auto Scaling)."
  type        = string
  default     = "10.10.11.0/24"
}

variable "app_subnet_b_cidr" {
  description = "Private application subnet CIDR in Availability Zone B (EC2 Auto Scaling)."
  type        = string
  default     = "10.10.12.0/24"
}

variable "data_subnet_a_cidr" {
  description = "Isolated database subnet CIDR in Availability Zone A (RDS Primary)."
  type        = string
  default     = "10.10.21.0/24"
}

variable "data_subnet_b_cidr" {
  description = "Isolated database subnet CIDR in Availability Zone B (RDS Standby)."
  type        = string
  default     = "10.10.22.0/24"
}

variable "high_availability_nat" {
  description = "Deploy one NAT Gateway per AZ (true for prod HA; false shares NAT A in dev)."
  type        = bool
  default     = true
}

variable "flow_logs_retention_days" {
  description = "CloudWatch Logs retention period (days) for VPC Flow Logs."
  type        = number
  default     = 30

  validation {
    condition     = contains([7, 14, 30, 60, 90], var.flow_logs_retention_days)
    error_message = "flow_logs_retention_days must be one of: 7, 14, 30, 60, 90."
  }
}

variable "app_port" {
  description = "TCP port exposed by the Gunicorn/Flask application on private EC2 targets."
  type        = number
  default     = 8000

  validation {
    condition     = var.app_port >= 1024 && var.app_port <= 65535
    error_message = "app_port must be between 1024 and 65535."
  }
}

# ==============================================================================
# Layer 02 — RDS PostgreSQL Multi-AZ
# ==============================================================================
variable "db_instance_class" {
  description = "RDS DB instance class (Graviton t4g recommended)."
  type        = string
  default     = "db.t4g.small"
}

variable "db_engine_version" {
  description = "PostgreSQL engine version."
  type        = string
  default     = "16.4"
}

variable "db_name" {
  description = "Initial logical database name."
  type        = string
  default     = "cloudpulsedb"
}

variable "db_master_username" {
  description = "Master database username (password is generated and managed in Secrets Manager)."
  type        = string
  default     = "cp_admin"
}

variable "db_allocated_storage_gib" {
  description = "Initial gp3 storage allocation in GiB."
  type        = number
  default     = 20
}

variable "db_max_allocated_storage_gib" {
  description = "Maximum storage autoscaling limit in GiB."
  type        = number
  default     = 100
}

variable "db_multi_az" {
  description = "Enable synchronous Multi-AZ standby replication with automatic failover."
  type        = bool
  default     = true
}

variable "db_backup_retention_days" {
  description = "Automated backup retention window in days (1-35)."
  type        = number
  default     = 7
}

variable "db_deletion_protection" {
  description = "Protect the RDS instance from accidental deletion."
  type        = bool
  default     = true
}

variable "db_skip_final_snapshot" {
  description = "Skip creating a final snapshot on destroy (recommended true only in dev/lab)."
  type        = bool
  default     = false
}

# ==============================================================================
# Layer 03 — Static Assets S3 & CloudFront OAC
# ==============================================================================
variable "cloudfront_price_class" {
  description = "CloudFront edge location price class."
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.cloudfront_price_class)
    error_message = "cloudfront_price_class must be PriceClass_100, PriceClass_200, or PriceClass_All."
  }
}

variable "force_destroy_static_bucket" {
  description = "Allow Terraform to empty and delete the versioned static S3 bucket on destroy."
  type        = bool
  default     = false
}

# ==============================================================================
# Layer 04 — Compute, ALB, WAFv2 & Optional Route 53
# ==============================================================================
variable "instance_type" {
  description = "EC2 instance type for private application servers."
  type        = string
  default     = "t3.small"
}

variable "asg_min_size" {
  description = "Minimum EC2 instances in the Auto Scaling Group."
  type        = number
  default     = 2
}

variable "asg_desired_capacity" {
  description = "Desired EC2 instances in the Auto Scaling Group."
  type        = number
  default     = 2
}

variable "asg_max_size" {
  description = "Maximum EC2 instances in the Auto Scaling Group."
  type        = number
  default     = 6
}

variable "target_cpu_utilization" {
  description = "Target average CPU utilization (%) for ASG target-tracking policy."
  type        = number
  default     = 50
}

variable "waf_rate_limit_per_5min" {
  description = "Maximum requests per source IP in a 5-minute window before AWS WAF blocks."
  type        = number
  default     = 1500
}

variable "domain_name" {
  description = "Optional FQDN for Route 53 Alias record (e.g., status.example.com)."
  type        = string
  default     = ""
}

variable "hosted_zone_id" {
  description = "Optional Route 53 Hosted Zone ID (required when domain_name is set)."
  type        = string
  default     = ""
}

variable "certificate_arn" {
  description = "Optional regional ACM certificate ARN to enable TLS 1.3 HTTPS on the ALB."
  type        = string
  default     = ""
}

# ==============================================================================
# Layer 05 — Observability & Alerting
# ==============================================================================
variable "alert_email" {
  description = "Optional email address to receive CloudWatch alarm notifications via SNS."
  type        = string
  default     = ""
}

variable "request_burst_threshold_per_target" {
  description = "Requests per target per minute threshold triggering ASG Step Scaling scale-out."
  type        = number
  default     = 400
}
