terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
  }

  # Production Remote State Backend (uncomment and configure before team/prod deployments)
  # backend "s3" {
  #   bucket       = "cloudpulse-terraform-state-<account-id>"
  #   key          = "cloudpulse/prod/terraform.tfstate"
  #   region       = "us-east-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}
