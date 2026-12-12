variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "app_subnet_ids" {
  type = list(string)
}

variable "alb_security_group_id" {
  type = string
}

variable "app_security_group_id" {
  type = string
}

variable "app_port" {
  type = number
}

variable "static_bucket_name" {
  type = string
}

variable "cloudfront_domain_name" {
  type = string
}

variable "db_endpoint_address" {
  type = string
}

variable "db_endpoint_port" {
  type = number
}

variable "db_name" {
  type = string
}

variable "db_master_secret_arn" {
  type = string
}

variable "instance_type" {
  type = string
}

variable "min_size" {
  type = number
}

variable "desired_capacity" {
  type = number
}

variable "max_size" {
  type = number
}

variable "target_cpu_utilization" {
  type = number
}

variable "waf_rate_limit_per_5min" {
  type = number
}

variable "domain_name" {
  type    = string
  default = ""
}

variable "hosted_zone_id" {
  type    = string
  default = ""
}

variable "certificate_arn" {
  type    = string
  default = ""
}
