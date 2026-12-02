# Problema 6 (auditoria): rastreabilidade e evidência contínua.
#  - CloudTrail multi-região com validação de integridade -> "quem fez o quê, quando"
#  - Bucket de logs com Object Lock (WORM) -> evidência não pode ser apagada nem alterada
#  - AWS Config + regras -> prova contínua de conformidade (histórico de configuração)
#  - GuardDuty + Security Hub + Access Analyzer -> detecção e postura
#  - Alarmes CIS (uso de root, criação de access key, mudança de IAM) -> resposta a incidente

data "aws_organizations_organization" "this" {}

locals {
  org_id       = data.aws_organizations_organization.this.id
  account_id   = data.aws_caller_identity.current.account_id
  audit_bucket = "paynorte-audit-logs-${local.account_id}"
}

variable "audit_log_retention_days" {
  description = "Retenção WORM dos logs. Demo: 30. Produção: conforme política regulatória (anos, modo COMPLIANCE)."
  type        = number
  default     = 30
}

# ---------------- KMS de segurança ----------------
data "aws_iam_policy_document" "security_kms" {
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${local.account_id}:root"]
    }
  }
  statement {
    sid       = "CloudTrailEncrypt"
    actions   = ["kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:${data.aws_partition.current.partition}:cloudtrail:*:${local.account_id}:trail/*"]
    }
  }
  statement {
    sid       = "ServicesUseKey"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type = "Service"
      identifiers = [
        "logs.${var.region}.amazonaws.com", "events.amazonaws.com",
        "cloudwatch.amazonaws.com", "config.amazonaws.com",
      ]
    }
  }
  # O AWS Config entrega ao S3 usando a sua service-linked role; ela precisa da chave.
  statement {
    sid       = "ConfigServiceLinkedRoleUseKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${local.account_id}:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"]
    }
  }
}

resource "aws_kms_key" "security" {
  count                   = var.enable_audit_baseline ? 1 : 0
  description             = "PayNorte - logs de auditoria e alertas de segurança"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.security_kms.json
}

resource "aws_kms_alias" "security" {
  count         = var.enable_audit_baseline ? 1 : 0
  name          = "alias/paynorte-security"
  target_key_id = aws_kms_key.security[0].key_id
}

# ---------------- Bucket de evidências (WORM) ----------------
resource "aws_s3_bucket" "audit" {
  count               = var.enable_audit_baseline ? 1 : 0
  bucket              = local.audit_bucket
  object_lock_enabled = true
}

resource "aws_s3_bucket_versioning" "audit" {
  count  = var.enable_audit_baseline ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_object_lock_configuration" "audit" {
  count  = var.enable_audit_baseline ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  rule {
    default_retention {
      mode = "GOVERNANCE" # produção: COMPLIANCE
      days = var.audit_log_retention_days
    }
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  count  = var.enable_audit_baseline ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.security[0].arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "audit" {
  count                   = var.enable_audit_baseline ? 1 : 0
  bucket                  = aws_s3_bucket.audit[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "audit_bucket" {
  count = var.enable_audit_baseline ? 1 : 0
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.audit[0].arn, "${aws_s3_bucket.audit[0].arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
  statement {
    sid       = "ServicesAclCheck"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.audit[0].arn]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }
  statement {
    sid     = "ServicesWrite"
    actions = ["s3:PutObject"]
    resources = [
      "${aws_s3_bucket.audit[0].arn}/AWSLogs/${local.account_id}/*",
      "${aws_s3_bucket.audit[0].arn}/AWSLogs/${local.org_id}/*", # trilha da organização
    ]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "audit" {
  count  = var.enable_audit_baseline ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  policy = data.aws_iam_policy_document.audit_bucket[0].json
}

# ---------------- CloudTrail ----------------
resource "aws_cloudwatch_log_group" "trail" {
  count             = var.enable_audit_baseline ? 1 : 0
  name              = "/paynorte/cloudtrail"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.security[0].arn
}

data "aws_iam_policy_document" "trail_to_cw_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "trail_to_cw" {
  count              = var.enable_audit_baseline ? 1 : 0
  name               = "paynorte-cloudtrail-to-cloudwatch"
  assume_role_policy = data.aws_iam_policy_document.trail_to_cw_trust.json
}

resource "aws_iam_role_policy" "trail_to_cw" {
  count = var.enable_audit_baseline ? 1 : 0
  name  = "write-trail-log-group"
  role  = aws_iam_role.trail_to_cw[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.trail[0].arn}:*"
    }]
  })
}

resource "aws_cloudtrail" "main" {
  count                         = var.enable_audit_baseline ? 1 : 0
  name                          = "paynorte-trail"
  s3_bucket_name                = aws_s3_bucket.audit[0].id
  is_multi_region_trail         = true
  is_organization_trail         = true # registra as ações de TODAS as contas da organização
  include_global_service_events = true
  enable_log_file_validation    = true # prova de que o log não foi adulterado
  kms_key_id                    = aws_kms_key.security[0].arn
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.trail[0].arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.trail_to_cw[0].arn
  depends_on                    = [aws_s3_bucket_policy.audit]
}

# ---------------- Alertas ----------------
resource "aws_sns_topic" "security_alerts" {
  count             = var.enable_audit_baseline ? 1 : 0
  name              = "paynorte-security-alerts"
  kms_master_key_id = aws_kms_key.security[0].id
}

resource "aws_sns_topic_policy" "security_alerts" {
  count = var.enable_audit_baseline ? 1 : 0
  arn   = aws_sns_topic.security_alerts[0].arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowAlertSources"
      Effect    = "Allow"
      Principal = { Service = ["events.amazonaws.com", "cloudwatch.amazonaws.com"] }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.security_alerts[0].arn
      Condition = { StringEquals = { "aws:SourceAccount" = local.account_id } }
    }]
  })
}

resource "aws_sns_topic_subscription" "security_email" {
  count     = var.enable_audit_baseline ? 1 : 0
  topic_arn = aws_sns_topic.security_alerts[0].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# Controles CIS: eventos que, no novo modelo de acesso, não deveriam acontecer.
locals {
  cis_alarms = {
    root-usage        = "{ $.userIdentity.type = \"Root\" && $.userIdentity.invokedBy NOT EXISTS && $.eventType != \"AwsServiceEvent\" }"
    access-key-create = "{ $.eventName = \"CreateAccessKey\" }"
    iam-user-create   = "{ $.eventName = \"CreateUser\" }"
    iam-policy-change = "{ ($.eventName = PutUserPolicy) || ($.eventName = AttachUserPolicy) || ($.eventName = AttachRolePolicy) || ($.eventName = PutRolePolicy) || ($.eventName = CreatePolicyVersion) }"
    trail-tamper      = "{ ($.eventName = StopLogging) || ($.eventName = DeleteTrail) || ($.eventName = UpdateTrail) }"
    console-no-mfa    = "{ ($.eventName = ConsoleLogin) && ($.additionalEventData.MFAUsed != \"Yes\") && ($.responseElements.ConsoleLogin = \"Success\") }"
  }
}

resource "aws_cloudwatch_log_metric_filter" "cis" {
  for_each       = var.enable_audit_baseline ? local.cis_alarms : {}
  name           = "cis-${each.key}"
  log_group_name = aws_cloudwatch_log_group.trail[0].name
  pattern        = each.value
  metric_transformation {
    name      = "cis-${each.key}"
    namespace = "PayNorte/Security"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "cis" {
  for_each            = var.enable_audit_baseline ? local.cis_alarms : {}
  alarm_name          = "paynorte-cis-${each.key}"
  namespace           = "PayNorte/Security"
  metric_name         = "cis-${each.key}"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.security_alerts[0].arn]
  depends_on          = [aws_cloudwatch_log_metric_filter.cis]
}

# ---------------- Detecção e postura ----------------
resource "aws_guardduty_detector" "main" {
  count                        = var.enable_audit_baseline ? 1 : 0
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"
}

resource "aws_cloudwatch_event_rule" "guardduty_high" {
  count       = var.enable_audit_baseline ? 1 : 0
  name        = "paynorte-guardduty-high"
  description = "Achados GuardDuty de severidade alta -> time de segurança"
  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
    detail        = { severity = [{ numeric = [">=", 7] }] }
  })
}

resource "aws_cloudwatch_event_target" "guardduty_high" {
  count = var.enable_audit_baseline ? 1 : 0
  rule  = aws_cloudwatch_event_rule.guardduty_high[0].name
  arn   = aws_sns_topic.security_alerts[0].arn
}

resource "aws_securityhub_account" "main" {
  count                    = var.enable_audit_baseline ? 1 : 0
  enable_default_standards = false
}

resource "aws_securityhub_standards_subscription" "fsbp" {
  count         = var.enable_audit_baseline ? 1 : 0
  standards_arn = "arn:${data.aws_partition.current.partition}:securityhub:${var.region}::standards/aws-foundational-security-best-practices/v/1.0.0"
  depends_on    = [aws_securityhub_account.main, aws_config_configuration_recorder_status.main] # padrões exigem o Config gravando
}

resource "aws_securityhub_standards_subscription" "cis" {
  count         = var.enable_audit_baseline ? 1 : 0
  standards_arn = "arn:${data.aws_partition.current.partition}:securityhub:${var.region}::standards/cis-aws-foundations-benchmark/v/3.0.0"
  depends_on    = [aws_securityhub_account.main, aws_config_configuration_recorder_status.main] # padrões exigem o Config gravando
}

resource "aws_accessanalyzer_analyzer" "account" {
  count         = var.enable_audit_baseline ? 1 : 0
  analyzer_name = "paynorte-external-access"
  type          = "ACCOUNT"
}

# ---------------- AWS Config ----------------
resource "aws_iam_service_linked_role" "config" {
  count            = var.enable_audit_baseline ? 1 : 0
  aws_service_name = "config.amazonaws.com"
}

resource "aws_config_configuration_recorder" "main" {
  count    = var.enable_audit_baseline ? 1 : 0
  name     = "paynorte"
  role_arn = aws_iam_service_linked_role.config[0].arn
  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "main" {
  count          = var.enable_audit_baseline ? 1 : 0
  name           = "paynorte"
  s3_bucket_name = aws_s3_bucket.config[0].id
  s3_kms_key_arn = aws_kms_key.security[0].arn
  depends_on     = [aws_config_configuration_recorder.main, aws_s3_bucket_policy.config]
}

resource "aws_config_configuration_recorder_status" "main" {
  count      = var.enable_audit_baseline ? 1 : 0
  name       = aws_config_configuration_recorder.main[0].name
  is_enabled = true
  depends_on = [aws_config_delivery_channel.main]
}

locals {
  config_rules = {
    "root-account-mfa-enabled"  = { id = "ROOT_ACCOUNT_MFA_ENABLED", params = null }
    "iam-root-access-key-check" = { id = "IAM_ROOT_ACCESS_KEY_CHECK", params = null }
    "access-keys-rotated"       = { id = "ACCESS_KEYS_ROTATED", params = jsonencode({ maxAccessKeyAge = "90" }) }
    "iam-user-no-policies"      = { id = "IAM_USER_NO_POLICIES_CHECK", params = null }
    "iam-no-admin-policies"     = { id = "IAM_POLICY_NO_STATEMENTS_WITH_ADMIN_ACCESS", params = null }
    "cloudtrail-enabled"        = { id = "CLOUD_TRAIL_ENABLED", params = null }
    "cloudtrail-log-validation" = { id = "CLOUD_TRAIL_LOG_FILE_VALIDATION_ENABLED", params = null }
    "ecr-scan-on-push"          = { id = "ECR_PRIVATE_IMAGE_SCANNING_ENABLED", params = null }
    "ecr-tag-immutability"      = { id = "ECR_PRIVATE_TAG_IMMUTABILITY_ENABLED", params = null }
    "s3-public-read-prohibited" = { id = "S3_BUCKET_PUBLIC_READ_PROHIBITED", params = null }
    "wafv2-logging-enabled"     = { id = "WAFV2_LOGGING_ENABLED", params = null }
  }
}

resource "aws_config_config_rule" "managed" {
  for_each         = var.enable_audit_baseline ? local.config_rules : {}
  name             = "paynorte-${each.key}"
  input_parameters = each.value.params
  source {
    owner             = "AWS"
    source_identifier = each.value.id
  }
  depends_on = [aws_config_configuration_recorder_status.main]
}

# ---------------- Custo (conta de demonstração) ----------------
resource "aws_budgets_budget" "monthly" {
  name         = "paynorte-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}

# Baseline de conta (custo zero): controles do Security Hub em nível de conta.
module "account_baseline" {
  source = "../modules/account-baseline"
}
