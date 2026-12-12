# ==============================================================================
# CloudPulse — Production High-Availability Environment
# ==============================================================================
project_name = "cloudpulse"
environment  = "prod"
aws_region   = "us-east-1"

# Layer 01: Network (Dual NAT Gateways for AZ-independent egress)
vpc_cidr                 = "10.10.0.0/16"
high_availability_nat    = true
flow_logs_retention_days = 30
app_port                 = 8000

# Layer 02: Database (RDS PostgreSQL 16 Multi-AZ)
db_instance_class            = "db.t4g.small"
db_engine_version            = "16.4"
db_multi_az                  = true
db_allocated_storage_gib     = 20
db_max_allocated_storage_gib = 100
db_backup_retention_days     = 7
db_deletion_protection       = true
db_skip_final_snapshot       = false

# Layer 03: Static CDN
cloudfront_price_class      = "PriceClass_100"
force_destroy_static_bucket = false

# Layer 04: Compute, ALB & WAFv2
instance_type           = "t3.small"
asg_min_size            = 2
asg_desired_capacity    = 2
asg_max_size            = 6
target_cpu_utilization  = 50
waf_rate_limit_per_5min = 1500

# Layer 05: Observability
request_burst_threshold_per_target = 400
