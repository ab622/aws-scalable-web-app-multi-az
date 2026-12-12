variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "public_subnet_a_cidr" {
  type = string
}

variable "public_subnet_b_cidr" {
  type = string
}

variable "app_subnet_a_cidr" {
  type = string
}

variable "app_subnet_b_cidr" {
  type = string
}

variable "data_subnet_a_cidr" {
  type = string
}

variable "data_subnet_b_cidr" {
  type = string
}

variable "high_availability_nat" {
  type = bool
}

variable "flow_logs_retention_days" {
  type = number
}

variable "app_port" {
  type = number
}
