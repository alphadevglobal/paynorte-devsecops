# Integração AWS -> Datadog por role com external ID (sem chave de acesso estática).
# Somente leitura e só sa-east-1. Conta da Datadog que assume a role: 464622532012.
resource "datadog_integration_aws_external_id" "this" {}

data "aws_iam_policy_document" "datadog_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::464622532012:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [datadog_integration_aws_external_id.this.id]
    }
  }
}

resource "aws_iam_role" "datadog" {
  name                 = "DatadogIntegrationRole"
  assume_role_policy   = data.aws_iam_policy_document.datadog_assume.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "datadog_read" {
  name = "datadog-read-metrics-and-tags"
  role = aws_iam_role.datadog.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "ReadOnlyTelemetry"
      Effect = "Allow"
      Action = [
        "cloudwatch:Get*", "cloudwatch:List*", "cloudwatch:Describe*",
        "ec2:Describe*", "elasticloadbalancing:Describe*",
        "wafv2:Get*", "wafv2:List*",
        "logs:Describe*", "logs:FilterLogEvents",
        "lambda:List*", "lambda:GetPolicy",
        "tag:GetResources", "tag:GetTagKeys", "tag:GetTagValues",
        "support:DescribeTrustedAdvisor*", "budgets:ViewBudget"
      ]
      Resource = "*"
    }]
  })
}

resource "datadog_integration_aws_account" "this" {
  aws_account_id = data.aws_caller_identity.current.account_id
  aws_partition  = "aws"
  account_tags   = ["env:${var.env}", "org:paynorte"]

  auth_config {
    aws_auth_config_role {
      role_name   = aws_iam_role.datadog.name
      external_id = datadog_integration_aws_external_id.this.id
    }
  }

  aws_regions {
    include_only = [var.region]
  }

  metrics_config {
    namespace_filters {
      include_only = ["AWS/ApplicationELB", "AWS/WAFV2", "AWS/EC2", "AWS/Lambda", "AWS/Logs"]
    }
  }

  logs_config {
    lambda_forwarder {
      lambdas = [aws_cloudformation_stack.forwarder.outputs["DatadogForwarderArn"]]
    }
  }

  resources_config {
    cloud_security_posture_management_collection = false
    extended_collection                          = false
  }

  traces_config {
    xray_services {}
  }

  depends_on = [aws_iam_role_policy.datadog_read]
}
