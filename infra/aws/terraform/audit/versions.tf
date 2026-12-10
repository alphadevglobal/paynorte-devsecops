terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }
  # Estado remoto no S3 (bucket criado por scripts/bootstrap-tfstate.sh), com lock nativo.
  # Bucket/chave em backend.hcl (local, não versionado):
  #   terraform init -backend-config=backend.hcl
  backend "s3" {}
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
