# Baseline de conta: configurações de CUSTO ZERO que fecham controles do Security Hub
# (FSBP/CIS) apontados como NON_COMPLIANT. Reutilizável em qualquer conta da organização.
#
# Controle (Security Hub)                         -> recurso
#   IAM.7/IAM.15/IAM.16 política de senha          -> aws_iam_account_password_policy
#   S3.1 bloqueio público no nível da conta        -> aws_s3_account_public_access_block
#   EC2.7 EBS criptografado por padrão             -> aws_ebs_encryption_by_default
#   EC2.182 snapshots EBS sem compartilhamento     -> aws_ebs_snapshot_block_public_access
#   SSM.7 documentos SSM sem compartilhamento      -> aws_ssm_service_setting (public sharing)
#   SSM.6 log de automações SSM                     -> aws_ssm_service_setting (log destination)
#   IAM.18 role de suporte da AWS                  -> aws_iam_role.support

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
}

# Vale para usuários IAM locais (que o modelo PayNorte proíbe por SCP); fica como defesa em
# profundidade e atende o CIS mesmo sem usuários.
resource "aws_iam_account_password_policy" "this" {
  minimum_password_length        = 14
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  password_reuse_prevention      = 24
  max_password_age               = 90
}

resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_ebs_encryption_by_default" "this" {
  enabled = true
}

resource "aws_ebs_snapshot_block_public_access" "this" {
  state = "block-all-sharing"
}

resource "aws_ssm_service_setting" "block_public_sharing" {
  setting_id    = "arn:${data.aws_partition.current.partition}:ssm:${local.region}:${local.account_id}:servicesetting/ssm/documents/console/public-sharing-permission"
  setting_value = "Disable"
}

resource "aws_ssm_service_setting" "automation_logging" {
  setting_id    = "arn:${data.aws_partition.current.partition}:ssm:${local.region}:${local.account_id}:servicesetting/ssm/automation/customer-script-log-destination"
  setting_value = "CloudWatch"
}

# Role para abrir/acompanhar chamados com a AWS (CIS 1.17). Só pode ser assumida por
# principais da própria conta e com MFA; ninguém a usa no dia a dia.
data "aws_iam_policy_document" "support_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${local.account_id}:root"]
    }
    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }
  }
}

resource "aws_iam_role" "support" {
  name                 = "paynorte-aws-support"
  description          = "Abertura de chamados com o AWS Support (CIS 1.17)"
  assume_role_policy   = data.aws_iam_policy_document.support_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "support" {
  role       = aws_iam_role.support.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AWSSupportAccess"
}
