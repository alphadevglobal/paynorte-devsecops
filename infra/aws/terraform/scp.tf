# Guardrails de organização (SCPs): valem até para quem é admin na conta.
# Aplicadas na OU de workloads (dev/hml/prod), nunca na conta de gerenciamento.

data "aws_iam_policy_document" "guardrails" {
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
      values   = ["arn:aws:iam::*:role/OrganizationAccountAccessRole"]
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
      values   = ["arn:aws:iam::*:role/OrganizationAccountAccessRole"]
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

  statement {
    sid       = "DenyLeavingOrg"
    effect    = "Deny"
    actions   = ["organizations:LeaveOrganization"]
    resources = ["*"]
  }

  # Dados de pagamento ficam no Brasil. us-east-1 liberado só para serviços globais.
  statement {
    sid    = "RegionRestriction"
    effect = "Deny"
    not_actions = [
      "iam:*", "sts:*", "organizations:*", "sso:*", "identitystore:*", "support:*", "budgets:*",
      "cloudfront:*", "route53:*", "waf:*", "wafv2:*", "shield:*", "acm:*", "health:*",
      "ce:*", "cur:*", "trustedadvisor:*", "kms:*", "securityhub:*", "access-analyzer:*",
    ]
    resources = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = ["sa-east-1", "us-east-1"]
    }
  }
}

resource "aws_organizations_policy" "guardrails" {
  count       = var.enable_org_guardrails ? 1 : 0
  name        = "paynorte-guardrails"
  description = "Protege trilha de auditoria, proíbe credenciais longas e root, restringe regiões"
  type        = "SERVICE_CONTROL_POLICY"
  content     = data.aws_iam_policy_document.guardrails.json
}

resource "aws_organizations_policy_attachment" "guardrails" {
  count     = var.enable_org_guardrails && var.workloads_ou_id != "" ? 1 : 0
  policy_id = aws_organizations_policy.guardrails[0].id
  target_id = var.workloads_ou_id
}
