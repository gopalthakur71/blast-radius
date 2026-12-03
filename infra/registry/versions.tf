terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # State kept locally (terraform.tfstate in this folder), like the other stacks.
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  # Same tags as infra/level0: the operator's ABAC fence and the account guardrail look for them.
  default_tags {
    tags = {
      Project   = "sre-lab"
      Owner     = "Gopal Thakur"
      Level     = "2"
      ManagedBy = "terraform"
    }
  }
}
