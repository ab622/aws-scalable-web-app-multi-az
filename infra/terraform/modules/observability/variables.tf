variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "asg_name" {
  type = string
}

variable "alb_arn_suffix" {
  type = string
}

variable "target_group_arn_suffix" {
  type = string
}

variable "waf_web_acl_name" {
  type = string
}

variable "db_instance_id" {
  type = string
}

variable "step_scale_out_policy_arn" {
  type = string
}

variable "step_scale_in_policy_arn" {
  type = string
}

variable "alert_email" {
  type    = string
  default = ""
}

variable "request_burst_threshold_per_target" {
  type = number
}
