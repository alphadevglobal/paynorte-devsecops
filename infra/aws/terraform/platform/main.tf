# Plataforma de produção da API Pix (conta de workload): rede + EKS.
# Desenhado para `terraform plan` neste laboratório; aplicar tem custo fixo relevante
# (control plane EKS, NAT, endpoints e nós). Ver README.

terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }
  # Estado no S3 com lock (bucket criado por scripts/bootstrap-tfstate.sh):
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
      Owner       = "plataforma"
    }
  }
}

data "aws_caller_identity" "current" {}

# Chave dos logs da plataforma (Flow Logs e logs do control plane)
data "aws_iam_policy_document" "logs_kms" {
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
  statement {
    sid       = "CloudWatchLogs"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["logs.${var.region}.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "logs" {
  description             = "Logs da plataforma ${var.environment}"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.logs_kms.json
}

module "network" {
  source                     = "../modules/network"
  name                       = "paynorte-${var.environment}"
  cidr                       = var.vpc_cidr
  az_count                   = 3
  single_nat_gateway         = var.environment != "prod"
  logs_kms_key_arn           = aws_kms_key.logs.arn
  enable_interface_endpoints = true
}

module "eks" {
  source              = "../modules/eks"
  name                = "paynorte-${var.environment}"
  environment         = var.environment
  kubernetes_version  = var.kubernetes_version
  private_subnet_ids  = module.network.private_subnet_ids
  logs_kms_key_arn    = aws_kms_key.logs.arn
  admin_role_arns     = var.eks_admin_role_arns
  viewer_role_arns    = var.eks_viewer_role_arns
  node_instance_types = var.node_instance_types
}
