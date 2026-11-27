terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    # Writes files on your laptop. Used to generate the Ansible inventory (inventory.tf).
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }

  # Level 0 keeps state locally (terraform.tfstate in this folder).
  # A later level moves it to S3 so it isn't lost with your laptop.
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  # Every resource gets these tags, so you can find (and pay for) the lab easily.
  default_tags {
    tags = {
      Project   = "sre-lab"
      Owner     = "Gopal Thakur"
      Level     = "0"
      ManagedBy = "terraform"
    }
  }
}
