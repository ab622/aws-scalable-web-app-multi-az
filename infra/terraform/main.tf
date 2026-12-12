# ==============================================================================
# CloudPulse — Root Terraform Composition (5-Layer Modular AWS Architecture)
# Mirrors the 5 layered CloudFormation stacks with 1:1 architectural parity.
# ==============================================================================

module "network" {
  source = "./modules/network"

  project_name             = var.project_name
  environment              = var.environment
  vpc_cidr                 = var.vpc_cidr
  public_subnet_a_cidr     = var.public_subnet_a_cidr
  public_subnet_b_cidr     = var.public_subnet_b_cidr
  app_subnet_a_cidr        = var.app_subnet_a_cidr
  app_subnet_b_cidr        = var.app_subnet_b_cidr
  data_subnet_a_cidr       = var.data_subnet_a_cidr
  data_subnet_b_cidr       = var.data_subnet_b_cidr
  high_availability_nat    = var.high_availability_nat
  flow_logs_retention_days = var.flow_logs_retention_days
  app_port                 = var.app_port
}

module "database" {
  source = "./modules/database"

  project_name              = var.project_name
  environment               = var.environment
  data_subnet_ids           = module.network.data_subnet_ids
  db_security_group_id      = module.network.db_security_group_id
  db_instance_class         = var.db_instance_class
  db_engine_version         = var.db_engine_version
  db_name                   = var.db_name
  db_master_username        = var.db_master_username
  allocated_storage_gib     = var.db_allocated_storage_gib
  max_allocated_storage_gib = var.db_max_allocated_storage_gib
  multi_az                  = var.db_multi_az
  backup_retention_days     = var.db_backup_retention_days
  deletion_protection       = var.db_deletion_protection
  skip_final_snapshot       = var.db_skip_final_snapshot
}

module "static_cdn" {
  source = "./modules/static_cdn"

  project_name         = var.project_name
  environment          = var.environment
  price_class          = var.cloudfront_price_class
  force_destroy_bucket = var.force_destroy_static_bucket
}

module "compute_alb" {
  source = "./modules/compute_alb"

  project_name            = var.project_name
  environment             = var.environment
  vpc_id                  = module.network.vpc_id
  public_subnet_ids       = module.network.public_subnet_ids
  app_subnet_ids          = module.network.app_subnet_ids
  alb_security_group_id   = module.network.alb_security_group_id
  app_security_group_id   = module.network.app_security_group_id
  app_port                = var.app_port
  static_bucket_name      = module.static_cdn.bucket_name
  cloudfront_domain_name  = module.static_cdn.cloudfront_domain_name
  db_endpoint_address     = module.database.db_endpoint_address
  db_endpoint_port        = module.database.db_endpoint_port
  db_name                 = module.database.db_name
  db_master_secret_arn    = module.database.db_master_secret_arn
  instance_type           = var.instance_type
  min_size                = var.asg_min_size
  desired_capacity        = var.asg_desired_capacity
  max_size                = var.asg_max_size
  target_cpu_utilization  = var.target_cpu_utilization
  waf_rate_limit_per_5min = var.waf_rate_limit_per_5min
  domain_name             = var.domain_name
  hosted_zone_id          = var.hosted_zone_id
  certificate_arn         = var.certificate_arn
}

module "observability" {
  source = "./modules/observability"

  project_name                       = var.project_name
  environment                        = var.environment
  asg_name                           = module.compute_alb.asg_name
  alb_arn_suffix                     = module.compute_alb.alb_arn_suffix
  target_group_arn_suffix            = module.compute_alb.target_group_arn_suffix
  waf_web_acl_name                   = module.compute_alb.waf_web_acl_name
  db_instance_id                     = module.database.db_instance_id
  step_scale_out_policy_arn          = module.compute_alb.step_scale_out_policy_arn
  step_scale_in_policy_arn           = module.compute_alb.step_scale_in_policy_arn
  alert_email                        = var.alert_email
  request_burst_threshold_per_target = var.request_burst_threshold_per_target
}
