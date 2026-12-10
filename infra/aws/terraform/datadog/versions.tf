# Observabilidade e detecção no Datadog (a Aptare usa Datadog), tudo como código:
#   - Forwarder (Lambda oficial, versão fixa) na conta de workload, sa-east-1: envia logs do
#     WAF e Flow Logs. Chave lida do Secrets Manager; nunca em variável ou no state em claro.
#   - Integração AWS (métricas de ALB, WAF, EC2) via role com external ID.
#   - Monitores de enumeração/automação, dashboard e notebook de investigação.
# Nada de "Criar pilha" no console: a pilha do forwarder é um recurso deste Terraform.
terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
    datadog = {
      source  = "DataDog/datadog"
      version = "~> 4.31.0"
    }
  }
  backend "s3" {}
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "paynorte-devsecops"
      ManagedBy = "terraform"
      Owner     = "plataforma"
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_secretsmanager_secret" "dd_api" {
  name = var.dd_api_key_secret
}

data "aws_secretsmanager_secret_version" "dd_api" {
  secret_id = data.aws_secretsmanager_secret.dd_api.id
}

data "aws_secretsmanager_secret_version" "dd_app" {
  secret_id = var.dd_app_key_secret
}

provider "datadog" {
  api_key = data.aws_secretsmanager_secret_version.dd_api.secret_string
  app_key = data.aws_secretsmanager_secret_version.dd_app.secret_string
  api_url = "https://api.${var.dd_site}/"
}
