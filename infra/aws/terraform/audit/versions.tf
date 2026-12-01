terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }
  # Estado remoto com lock e criptografia (criar o bucket antes; ver docs/aws-iam-setup.md):
  # backend "s3" {
  #   bucket       = "paynorte-tfstate-<ACCOUNT_ID>"
  #   key          = "security-baseline/terraform.tfstate"
  #   region       = "sa-east-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "paynorte-devsecops"
      ManagedBy   = "terraform"
      Environment = var.environment
      Owner       = "plataforma-seguranca"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
