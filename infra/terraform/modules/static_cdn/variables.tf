variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "price_class" {
  type = string
}

variable "force_destroy_bucket" {
  type    = bool
  default = false
}
