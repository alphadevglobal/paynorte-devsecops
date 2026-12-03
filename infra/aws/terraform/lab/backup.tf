# Política de backup do laboratório (AWS Backup). Metas de RTO/RPO e o desenho de produção em
# docs/backup-continuidade.md. No laboratório a API é stateless e o cluster é reconstruído pelo
# GitOps; o backup cobre o nó (EBS) e o bucket do trust store do mTLS (CA dos clientes Pix).
# Produção: vault com Vault Lock em modo compliance, cópia para outra região e conta de backup.
resource "aws_kms_key" "backup" {
  description             = "PayNorte lab - cofre do AWS Backup"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_backup_vault" "lab" {
  name          = "paynorte-lab"
  kms_key_arn   = aws_kms_key.backup.arn
  force_destroy = true # laboratório: destruído após a demo; produção usa Vault Lock
}

resource "aws_backup_plan" "lab" {
  name = "paynorte-lab-diario"

  # RPO de 24 h para o laboratório; em produção o banco usa PITR (RPO de minutos)
  rule {
    rule_name                    = "diario-02h-brt"
    target_vault_name            = aws_backup_vault.lab.name
    schedule                     = "cron(0 5 * * ? *)" # 05:00 UTC = 02:00 BRT
    schedule_expression_timezone = "UTC"
    start_window                 = 60
    completion_window            = 180
    lifecycle {
      delete_after = 7 # laboratório; produção: 35 dias + mensal por 1 ano
    }
    recovery_point_tags = { Backup = "paynorte-lab-diario" }
  }
}

data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "paynorte-lab-backup"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
}

resource "aws_iam_role_policy_attachment" "backup" {
  for_each = toset([
    "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup",
    "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores",
    "arn:aws:iam::aws:policy/AWSBackupServiceRolePolicyForS3Backup",
    "arn:aws:iam::aws:policy/AWSBackupServiceRolePolicyForS3Restore",
  ])
  role       = aws_iam_role.backup.name
  policy_arn = each.value
}

resource "aws_backup_selection" "lab" {
  name         = "no-e-truststore"
  plan_id      = aws_backup_plan.lab.id
  iam_role_arn = aws_iam_role.backup.arn
  resources = [
    aws_instance.node.arn,
    aws_s3_bucket.truststore.arn,
  ]
}

output "backup_vault" {
  value = aws_backup_vault.lab.name
}
