# Who may do what in this AWS account: the lab operator user (and later SSM Run As + CloudTrail).
# Own folder, own state file, like infra/budget. Never run destroy here: this outlives the lab.
# Apply this folder as gt71 (the admin). Everything else (level0 etc.) runs as sre-lab-operator.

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

  default_tags {
    tags = {
      Project   = "sre-lab"
      ManagedBy = "terraform"
    }
  }
}
