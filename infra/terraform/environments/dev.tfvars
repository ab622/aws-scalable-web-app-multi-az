# ==============================================================================
# CloudPulse — Cost-Reduced Development / Sandbox Environment
# ==============================================================================
project_name = "cloudpulse"
environment  = "dev"
aws_region   = "us-east-1"

# Layer 01: Network (Single shared NAT Gateway for dev cost savings)
vpc_cidr                 = "10.10.0.0/16"
high_availability_nat    = false
flow_logs_retention_days = 7
app_port                 = 8000

# Layer 02: Database (Single-AZ Graviton micro with easy lab teardown)
db_instance_class            = "db.t4g.micro"
db_engine_version            = "16.4"
db_multi_az                  = false
db_allocated_storage_gib     = 20
db_max_allocated_storage_gib = 50
db_backup_retention_days     = 1
db_deletion_protection       = false
db_skip_final_snapshot       = true

# Layer 03: Static CDN
cloudfront_price_class      = "PriceClass_100"
force_destroy_static_bucket = true

# Layer 04: Compute, ALB & WAFv2
instance_type           = "t3.micro"
asg_min_size            = 2
asg_desired_capacity    = 2
asg_max_size            = 4
target_cpu_utilization  = 60
waf_rate_limit_per_5min = 2000

# Layer 05: Observability
request_burst_threshold_per_target = 300
