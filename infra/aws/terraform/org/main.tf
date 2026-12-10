# Guardrails da organização (rodar na conta de gerenciamento).
#
# Estrutura resultante:
#   Root  (FullAWSAccess + ManagedAccountSecurityControlPolicy + RCP da AWS)
#   ├── OU Workloads  -> paynorte-guardrails (recursos só em sa-east-1, sem root,
#   │                    sem credencial longa, trilha de auditoria protegida)
#   │     └── conta de workload
#   ├── conta Identity Delegated Admin -> SCP de região da AWS anexada direto nela
#   └── conta de gerenciamento (SCPs não se aplicam a ela)
#
# SCPs são cumulativas: um Deny herdado da Root não pode ser liberado numa OU.
# Por isso a SCP de região da AWS sai da Root e passa a valer só na conta de identidade.

terraform {
  # Estado remoto no S3 (bucket criado por scripts/bootstrap-tfstate.sh), com lock nativo.
  # Bucket/chave em backend.hcl (local, não versionado):
  #   terraform init -backend-config=backend.hcl
  backend "s3" {}
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }
}

provider "aws" {
  region = var.region
}

data "aws_organizations_organization" "this" {}

locals {
  root_id = data.aws_organizations_organization.this.roots[0].id

  # Papel que a própria AWS usa para administrar as contas no novo modelo de acesso.
  # Fica fora dos nossos Denies para não quebrar o gerenciamento da AWS.
  exempt_principals = concat(
    ["arn:aws:iam::*:role/managed/AWSManagedAccountManagementAccessRole"],
    var.break_glass_role_arns,
  )

  # Serviços globais (ou de plano de controle) que precisam funcionar fora de sa-east-1.
  global_actions = [
    "access-analyzer:*", "account:*", "acm:*", "artifact:*", "aws-portal:*", "billing:*",
    "budgets:*", "ce:*", "cloudfront:*", "cloudshell:*", "cloudtrail:LookupEvents",
    "consoleapp:*", "cur:*", "ec2:DescribeRegions", "freetier:*", "health:*", "iam:*",
    "identitystore:*", "identitystore-auth:*", "invoicing:*", "notifications:*",
    "organizations:*", "payments:*", "pricing:*", "q:*", "route53:*", "route53domains:*",
    "s3:GetBucketLocation", "s3:ListAllMyBuckets", "servicequotas:*", "shield:*", "signin:*",
    "sso:*", "sso-directory:*", "sso-oauth:*", "sts:*", "support:*", "supportplans:*",
    "tag:GetResources", "tax:*", "trustedadvisor:*", "uxc:*", "waf:*", "wafv2:*",
  ]
}

resource "aws_organizations_organizational_unit" "workloads" {
  name      = "Workloads"
  parent_id = local.root_id
}

# Conta de workload já existente: importada e movida para a OU Workloads.
import {
  to = aws_organizations_account.workload
  id = var.workload_account_id
}

resource "aws_organizations_account" "workload" {
  name              = var.workload_account_name
  email             = var.workload_account_email
  parent_id         = aws_organizations_organizational_unit.workloads.id
  close_on_deletion = false

  lifecycle {
    prevent_destroy = true # nunca remover/fechar a conta por engano via Terraform
    ignore_changes  = [name, email, iam_user_access_to_billing, role_name, tags]
  }
}

data "aws_iam_policy_document" "guardrails" {
  statement {
    sid         = "DataResidencyBrazil"
    effect      = "Deny"
    not_actions = local.global_actions
    resources   = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = var.allowed_regions
    }
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = local.exempt_principals
    }
  }

  statement {
    sid       = "ProtectAuditAndDetection"
    effect    = "Deny"
    resources = ["*"]
    actions = [
      "cloudtrail:StopLogging", "cloudtrail:DeleteTrail", "cloudtrail:UpdateTrail", "cloudtrail:PutEventSelectors",
      "guardduty:DeleteDetector", "guardduty:DisassociateFromMasterAccount", "guardduty:UpdateDetector",
      "config:StopConfigurationRecorder", "config:DeleteConfigurationRecorder", "config:DeleteDeliveryChannel",
      "securityhub:DisableSecurityHub", "access-analyzer:DeleteAnalyzer",
    ]
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = local.exempt_principals
    }
  }

  statement {
    sid       = "NoLongLivedCredentials"
    effect    = "Deny"
    resources = ["*"]
    actions   = ["iam:CreateUser", "iam:CreateAccessKey", "iam:CreateLoginProfile"]
    condition {
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = local.exempt_principals
    }
  }

  statement {
    sid       = "DenyRootUser"
    effect    = "Deny"
    actions   = ["*"]
    resources = ["*"]
    condition {
      test     = "StringLike"
      variable = "aws:PrincipalArn"
      values   = ["arn:aws:iam::*:root"]
    }
  }
}

resource "aws_organizations_policy" "guardrails" {
  name        = "paynorte-guardrails"
  description = "Residencia de dados em sa-east-1, sem root, sem credencial longa, auditoria protegida"
  type        = "SERVICE_CONTROL_POLICY"
  content     = data.aws_iam_policy_document.guardrails.minified_json
}

resource "aws_organizations_policy_attachment" "guardrails_workloads" {
  policy_id = aws_organizations_policy.guardrails.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

# SCP de região criada pela AWS: passa a valer diretamente na conta de identidade
# (mesmo efeito que tinha lá via Root). A remoção dela da Root é feita depois que
# este anexo existir — ver README deste módulo.
resource "aws_organizations_policy_attachment" "aws_region_policy_identity" {
  policy_id = var.aws_region_policy_id
  target_id = var.identity_account_id
}
