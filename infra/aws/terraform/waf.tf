# Problema 5: API Pix pública sofrendo bots e enumeração de chaves, sem WAF.
#
# Camadas (da mais barata para a mais específica):
#   0-3  Reputação de IP, entradas maliciosas conhecidas e OWASP comum (managed rules AWS)
#   4    Bot Control em modo COUNT (observa 2 semanas antes de bloquear: evita derrubar cliente legítimo)
#   10   Rate limit na CONSULTA DE CHAVES por IP          -> 429
#   11   Rate limit na CONSULTA DE CHAVES por credencial  -> 429 (pega botnet com muitos IPs e mesmo token)
#   12   Rate limit mais agressivo para origem fora do Brasil
#   20   Rate limit global por IP (anti-flood)
# O WAF não sabe se a chave existe. A regra de negócio "chave inexistente custa mais"
# fica na aplicação (LookupRateLimiter). Defesa em profundidade.

locals {
  waf_enabled     = var.enable_waf
  waf_kms_key_arn = var.logs_kms_key_arn == "" ? null : var.logs_kms_key_arn
  key_lookup_path = "/api/v1/pix/keys/"
}

resource "aws_wafv2_web_acl" "pix" {
  count       = local.waf_enabled ? 1 : 0
  name        = "paynorte-pix-api"
  description = "API Pix publica - bots, enumeracao de chaves e flood"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  custom_response_body {
    key          = "rate_limited"
    content_type = "APPLICATION_JSON"
    content      = jsonencode({ type = "about:blank", title = "Too Many Requests", status = 429, detail = "Limite de requisicoes excedido." })
  }

  # ---------- 0-3: managed rules ----------
  rule {
    name     = "aws-ip-reputation"
    priority = 0
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesAmazonIpReputationList"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "ip-reputation"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "aws-anonymous-ip"
    priority = 1
    override_action {
      count {} # VPN/proxy/hosting: observa e rotula; o rótulo alimenta análise e regras futuras
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesAnonymousIpList"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "anonymous-ip"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "aws-known-bad-inputs"
    priority = 2
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "known-bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "aws-common"
    priority = 3
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesCommonRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "common"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 4: Bot Control ----------
  rule {
    name     = "aws-bot-control"
    priority = 4
    override_action {
      count {} # fase 1: observar. Fase 2: bloquear categorias confirmadas pelos logs
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesBotControlRuleSet"
        managed_rule_group_configs {
          aws_managed_rules_bot_control_rule_set {
            inspection_level = "COMMON"
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "bot-control"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 10: consulta de chaves por IP ----------
  rule {
    name     = "rate-key-lookup-per-ip"
    priority = 10
    action {
      block {
        custom_response {
          response_code            = 429
          custom_response_body_key = "rate_limited"
          response_header {
            name  = "Retry-After"
            value = "300"
          }
        }
      }
    }
    statement {
      rate_based_statement {
        limit                 = 100
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
        scope_down_statement {
          byte_match_statement {
            search_string         = local.key_lookup_path
            positional_constraint = "STARTS_WITH"
            field_to_match {
              uri_path {}
            }
            text_transformation {
              priority = 0
              type     = "LOWERCASE"
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-key-lookup-ip"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 11: consulta de chaves por credencial ----------
  rule {
    name     = "rate-key-lookup-per-credential"
    priority = 11
    action {
      block {
        custom_response {
          response_code            = 429
          custom_response_body_key = "rate_limited"
        }
      }
    }
    statement {
      rate_based_statement {
        limit                 = 300
        evaluation_window_sec = 300
        aggregate_key_type    = "CUSTOM_KEYS"
        custom_key {
          header {
            name = "authorization"
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
        scope_down_statement {
          byte_match_statement {
            search_string         = local.key_lookup_path
            positional_constraint = "STARTS_WITH"
            field_to_match {
              uri_path {}
            }
            text_transformation {
              priority = 0
              type     = "LOWERCASE"
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-key-lookup-credential"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 12: origem fora do Brasil, limite menor ----------
  rule {
    name     = "rate-non-br"
    priority = 12
    action {
      block {
        custom_response {
          response_code            = 429
          custom_response_body_key = "rate_limited"
        }
      }
    }
    statement {
      rate_based_statement {
        limit                 = 50
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
        scope_down_statement {
          not_statement {
            statement {
              geo_match_statement {
                country_codes = ["BR"]
              }
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-non-br"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 20: anti-flood global ----------
  rule {
    name     = "rate-global-per-ip"
    priority = 20
    action {
      block {
        custom_response {
          response_code            = 429
          custom_response_body_key = "rate_limited"
        }
      }
    }
    statement {
      rate_based_statement {
        limit                 = 2000
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-global-ip"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "paynorte-pix-api"
    sampled_requests_enabled   = true
  }
}

resource "aws_wafv2_web_acl_association" "pix_alb" {
  count        = local.waf_enabled && var.waf_alb_arn != "" ? 1 : 0
  resource_arn = var.waf_alb_arn
  web_acl_arn  = aws_wafv2_web_acl.pix[0].arn
}

# ---------- Logs do WAF (evidência + investigação) ----------
resource "aws_cloudwatch_log_group" "waf" {
  count             = local.waf_enabled ? 1 : 0
  name              = "aws-waf-logs-paynorte-pix-api" # prefixo obrigatório
  retention_in_days = 365
  kms_key_id        = local.waf_kms_key_arn
}

resource "aws_cloudwatch_log_resource_policy" "waf" {
  count       = local.waf_enabled ? 1 : 0
  policy_name = "paynorte-waf-logs"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "delivery.logs.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "${aws_cloudwatch_log_group.waf[0].arn}:*"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:${data.aws_partition.current.partition}:logs:${var.region}:${data.aws_caller_identity.current.account_id}:*" }
      }
    }]
  })
}

resource "aws_wafv2_web_acl_logging_configuration" "pix" {
  count                   = local.waf_enabled ? 1 : 0
  resource_arn            = aws_wafv2_web_acl.pix[0].arn
  log_destination_configs = [aws_cloudwatch_log_group.waf[0].arn]
  redacted_fields {
    single_header {
      name = "authorization" # credencial nunca vai para log
    }
  }
  depends_on = [aws_cloudwatch_log_resource_policy.waf]
}

# ---------- Alarmes -> runbook de incidente (docs/runbook-incidente-pix.md) ----------
resource "aws_cloudwatch_metric_alarm" "waf_enumeration" {
  for_each = local.waf_enabled ? {
    "rate-key-lookup-ip"         = 50
    "rate-key-lookup-credential" = 20
    "rate-global-ip"             = 200
  } : {}
  alarm_name          = "paynorte-waf-${each.key}"
  alarm_description   = "Possível enumeração/bot na API Pix. Seguir runbook-incidente-pix."
  namespace           = "AWS/WAFV2"
  metric_name         = "BlockedRequests"
  dimensions          = { WebACL = aws_wafv2_web_acl.pix[0].name, Rule = each.key, Region = var.region }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = each.value
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.security_alerts_topic_arn == "" ? [] : [var.security_alerts_topic_arn]
}
