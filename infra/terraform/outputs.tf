output "application_url" {
  description = "Public entry point for CloudPulse."
  value       = module.compute_alb.application_url
}

output "alb_dns_name" {
  description = "Internet-facing Application Load Balancer DNS name."
  value       = module.compute_alb.alb_dns_name
}

output "cloudfront_domain_name" {
  description = "Amazon CloudFront HTTPS domain serving static assets."
  value       = module.static_cdn.cloudfront_domain_name
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID (used for cache invalidations)."
  value       = module.static_cdn.cloudfront_distribution_id
}

output "static_assets_bucket_name" {
  description = "Private encrypted S3 bucket storing static assets and application bundles."
  value       = module.static_cdn.bucket_name
}

output "vpc_id" {
  description = "CloudPulse VPC ID."
  value       = module.network.vpc_id
}

output "rds_endpoint" {
  description = "Private DNS endpoint for the RDS PostgreSQL Multi-AZ database."
  value       = module.database.db_endpoint_address
}

output "rds_secret_arn" {
  description = "Secrets Manager ARN for RDS-managed master database credentials."
  value       = module.database.db_master_secret_arn
}

output "asg_name" {
  description = "EC2 Auto Scaling Group name."
  value       = module.compute_alb.asg_name
}

output "cloudwatch_dashboard_name" {
  description = "CloudWatch unified operations dashboard name."
  value       = module.observability.dashboard_name
}

output "sns_alert_topic_arn" {
  description = "Encrypted SNS topic ARN for operational alerts."
  value       = module.observability.sns_topic_arn
}
