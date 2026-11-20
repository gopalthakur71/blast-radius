# Budgets live here, in their own Terraform folder with their own state file.
# Never run destroy in this folder: these alerts must outlive the lab.

terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  # Same tags as level0, minus Level: these budgets don't belong to one level.
  # Without this block, Terraform would strip the tags the old level0 code put on sre-lab-monthly.
  default_tags {
    tags = {
      Project   = "sre-lab"
      ManagedBy = "terraform"
    }
  }
}
