# Laboratório de demonstração na conta de workload (sa-east-1):
#   EC2 (k3s + ArgoCD) sem nenhuma porta de entrada aberta para a internet; acesso só via
#   SSM Session Manager (sem SSH, sem chave). ALB INTERNO com mTLS (trust store da CA
#   PayNorte) + WAF na frente da API. A API Pix não tem URL pública: no Pix real a
#   comunicação é por rede privada (RSFN) com lista de IPs autorizados.
# Custo aproximado: ~US$ 3/dia (EC2 t3.medium, ALB, WAF, IPv4 público, logs). Destruir após a demo.
terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }
  backend "s3" {}
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "paynorte-devsecops"
      ManagedBy   = "terraform"
      Environment = "lab"
      Owner       = "plataforma"
      TTL         = "destruir-apos-demo"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}
