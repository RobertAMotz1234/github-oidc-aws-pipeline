# Which Terraform and which AWS provider version this code expects.
terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region

  # Every resource gets these tags automatically (handy for cost tracking).
  default_tags {
    tags = {
      Project   = "github-oidc-aws-pipeline"
      ManagedBy = "terraform"
    }
  }
}
