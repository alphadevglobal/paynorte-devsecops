# WAF da API Pix (Problema 5: bots e enumeração de chaves).
#
# Camadas, da mais barata para a mais específica:
#   0   Bloqueio emergencial por IP (IOC confirmado no incidente)            -> 403
#   1-4 Reputação de IP, IP anônimo (count), entradas maliciosas, OWASP comum (gerenciadas AWS)
#   5   Ferramentas de ataque no User-Agent (sqlmap, nuclei, nikto...)        -> 403 sempre
#   6   Clientes HTTP genéricos (curl, python-requests, Go...)                -> count | block
#       Alavanca de incidente: no ataque real de automação, bloquear "curl" foi o que estancou.
#       No dia a dia fica em count (rótulo + métrica) para não derrubar integrador legítimo.
#   7   Modelo positivo: GET na consulta com chave em formato válido, ou POST    -> 403
#       exatamente na rota de pagamento; qualquer outra coisa é bloqueada

#   8   Limites de tamanho (path, query, corpo só no pagamento até 1 KB, Authorization) -> 403
#   9   Bot Control (opcional, count na fase 1)
#   10  Rate limit da consulta por IP                                          -> 429
#   11  Rate limit da consulta por credencial (botnet com muitos IPs)          -> 429
#   12  Rate limit menor para origem fora do Brasil (redes privadas excluídas)  -> 429
#   20  Anti-flood global por IP                                               -> 429
# O WAF não sabe se a chave existe: "chave inexistente custa mais" fica na aplicação
# (token bucket por cliente). Defesa em profundidade.

locals {
  kms_key_arn = var.logs_kms_key_arn == "" ? null : var.logs_kms_key_arn
  # Modelo positivo: só os formatos de chave Pix que a API aceita (PixKeyType.java), com '+' e
  # '@' também na forma codificada (%2B, %40). Um regex por formato (limite de 200 caracteres).
  # Medido com GoTestWAF: a regra genérica anterior deixava passar payloads em Base64 no caminho.
  key_prefix = "^${replace(var.key_lookup_path, "/", "\\/")}"
  key_path_regexes = [
    "${local.key_prefix}([0-9]{11}|[0-9]{14})$",                                              # CPF, CNPJ
    "${local.key_prefix}(\\+|%2B)55[0-9]{10,11}$",                                            # celular
    "${local.key_prefix}[A-Za-z0-9._%+-]{1,64}(@|%40)[A-Za-z0-9.-]{1,185}\\.[A-Za-z]{2,10}$", # e-mail
    "${local.key_prefix}[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",       # aleatória (EVP)
  ]
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

resource "aws_wafv2_ip_set" "emergency" {
  name               = "${var.name}-emergency-block"
  description        = "IOCs confirmados em incidente - revisar ao encerrar"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  addresses          = var.emergency_block_cidrs
}

# Redes privadas (RFC 1918) não têm país: sem esta exceção, o tráfego interno (RSFN em produção,
# VPC no laboratório) caía no limite "fora do Brasil". Achado pelo simulador de PSPs.
resource "aws_wafv2_ip_set" "private_networks" {
  name               = "${var.name}-private-networks"
  description        = "Redes privadas fora do limite de origem estrangeira"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  addresses          = var.private_cidrs
}

resource "aws_wafv2_regex_pattern_set" "attack_tools" {
  name        = "${var.name}-attack-tools-ua"
  description = "Scanners e ferramentas de ataque"
  scope       = "REGIONAL"
  dynamic "regular_expression" {
    for_each = ["(?i)(sqlmap|nikto|nuclei|nmap|masscan|zgrab|ffuf|gobuster|dirbuster|wfuzz|hydra|acunetix|nessus)", "(?i)^(httpx|feroxbuster|katana)"]
    content {
      regex_string = regular_expression.value
    }
  }
}

resource "aws_wafv2_regex_pattern_set" "http_clients" {
  name        = "${var.name}-http-client-ua"
  description = "Clientes HTTP genericos usados em automacao"
  scope       = "REGIONAL"
  dynamic "regular_expression" {
    for_each = ["(?i)^curl\\/", "(?i)^(python-requests|python-urllib|aiohttp|httpie)", "(?i)^(go-http-client|wget|libwww-perl|okhttp|java\\/|apache-httpclient|postmanruntime|insomnia)"]
    content {
      regex_string = regular_expression.value
    }
  }
}

resource "aws_wafv2_regex_pattern_set" "key_path" {
  name        = "${var.name}-key-lookup-path"
  description = "Formato aceito da rota de consulta de chave"
  scope       = "REGIONAL"
  dynamic "regular_expression" {
    for_each = local.key_path_regexes
    content {
      regex_string = regular_expression.value
    }
  }
}

resource "aws_wafv2_web_acl" "this" {
  name        = var.name
  description = "API Pix - bots, enumeracao de chaves, automacao e flood"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  custom_response_body {
    key          = "rate_limited"
    content_type = "APPLICATION_JSON"
    content      = jsonencode({ type = "about:blank", title = "Too Many Requests", status = 429, detail = "Limite de requisicoes excedido." })
  }

  custom_response_body {
    key          = "forbidden"
    content_type = "APPLICATION_JSON"
    content      = jsonencode({ type = "about:blank", title = "Forbidden", status = 403, detail = "Requisicao bloqueada pela politica de seguranca." })
  }

  # ---------- 0: bloqueio emergencial ----------
  rule {
    name     = "emergency-ip-block"
    priority = 0
    action {
      block {
        custom_response {
          response_code            = 403
          custom_response_body_key = "forbidden"
        }
      }
    }
    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.emergency.arn
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "emergency-ip-block"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 1-4: regras gerenciadas ----------
  dynamic "rule" {
    for_each = [
      { name = "aws-ip-reputation", group = "AWSManagedRulesAmazonIpReputationList", priority = 1, count = false },
      { name = "aws-anonymous-ip", group = "AWSManagedRulesAnonymousIpList", priority = 2, count = true }, # VPN/proxy/hosting: rotula
      { name = "aws-known-bad-inputs", group = "AWSManagedRulesKnownBadInputsRuleSet", priority = 3, count = false },
      { name = "aws-common", group = "AWSManagedRulesCommonRuleSet", priority = 4, count = false },
    ]
    content {
      name     = rule.value.name
      priority = rule.value.priority
      override_action {
        dynamic "count" {
          for_each = rule.value.count ? [1] : []
          content {}
        }
        dynamic "none" {
          for_each = rule.value.count ? [] : [1]
          content {}
        }
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.value.group
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.value.name
        sampled_requests_enabled   = true
      }
    }
  }

  # ---------- 5: ferramentas de ataque ----------
  rule {
    name     = "block-attack-tools-ua"
    priority = 5
    action {
      block {
        custom_response {
          response_code            = 403
          custom_response_body_key = "forbidden"
        }
      }
    }
    statement {
      regex_pattern_set_reference_statement {
        arn = aws_wafv2_regex_pattern_set.attack_tools.arn
        field_to_match {
          single_header {
            name = "user-agent"
          }
        }
        text_transformation {
          priority = 0
          type     = "NONE"
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "block-attack-tools-ua"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 6: clientes HTTP genéricos (alavanca de incidente) ----------
  rule {
    name     = "http-client-tools-ua"
    priority = 6
    action {
      dynamic "block" {
        for_each = var.http_client_ua_action == "block" ? [1] : []
        content {
          custom_response {
            response_code            = 403
            custom_response_body_key = "forbidden"
          }
        }
      }
      dynamic "count" {
        for_each = var.http_client_ua_action == "count" ? [1] : []
        content {}
      }
    }
    rule_label {
      name = "paynorte:client:generic-http-tool"
    }
    statement {
      or_statement {
        statement {
          regex_pattern_set_reference_statement {
            arn = aws_wafv2_regex_pattern_set.http_clients.arn
            field_to_match {
              single_header {
                name = "user-agent"
              }
            }
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
        # sem User-Agent: automação mal feita, nenhum SDK legítimo omite
        statement {
          not_statement {
            statement {
              size_constraint_statement {
                comparison_operator = "GT"
                size                = 0
                field_to_match {
                  single_header {
                    name = "user-agent"
                  }
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "http-client-tools-ua"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 7: modelo positivo (só o que a API aceita) ----------
  rule {
    name     = "allow-only-key-lookup"
    priority = 7
    action {
      block {
        custom_response {
          response_code            = 403
          custom_response_body_key = "forbidden"
        }
      }
    }
    statement {
      not_statement {
        statement {
          or_statement {
            statement {
              and_statement {
                statement {
                  byte_match_statement {
                    search_string         = "GET"
                    positional_constraint = "EXACTLY"
                    field_to_match {
                      method {}
                    }
                    text_transformation {
                      priority = 0
                      type     = "NONE"
                    }
                  }
                }
                statement {
                  regex_pattern_set_reference_statement {
                    arn = aws_wafv2_regex_pattern_set.key_path.arn
                    field_to_match {
                      uri_path {}
                    }
                    text_transformation {
                      priority = 0
                      type     = "NONE"
                    }
                  }
                }
              }
            }
            statement {
              and_statement {
                statement {
                  byte_match_statement {
                    search_string         = "POST"
                    positional_constraint = "EXACTLY"
                    field_to_match {
                      method {}
                    }
                    text_transformation {
                      priority = 0
                      type     = "NONE"
                    }
                  }
                }
                statement {
                  byte_match_statement {
                    search_string         = var.payment_path
                    positional_constraint = "EXACTLY"
                    field_to_match {
                      uri_path {}
                    }
                    text_transformation {
                      priority = 0
                      type     = "NONE"
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "allow-only-key-lookup"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 8: limites de tamanho ----------
  rule {
    name     = "size-limits"
    priority = 8
    action {
      block {
        custom_response {
          response_code            = 403
          custom_response_body_key = "forbidden"
        }
      }
    }
    statement {
      or_statement {
        statement {
          size_constraint_statement {
            comparison_operator = "GT"
            size                = 1024 # pagamento: JSON pequeno (chave, valor, descrição)
            field_to_match {
              body {
                oversize_handling = "MATCH"
              }
            }
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
        statement {
          and_statement {
            statement {
              size_constraint_statement {
                comparison_operator = "GT"
                size                = 0 # fora do pagamento não há corpo (consulta é GET)
                field_to_match {
                  body {
                    oversize_handling = "MATCH"
                  }
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
            statement {
              not_statement {
                statement {
                  byte_match_statement {
                    search_string         = var.payment_path
                    positional_constraint = "EXACTLY"
                    field_to_match {
                      uri_path {}
                    }
                    text_transformation {
                      priority = 0
                      type     = "NONE"
                    }
                  }
                }
              }
            }
          }
        }
        statement {
          size_constraint_statement {
            comparison_operator = "GT"
            size                = 256
            field_to_match {
              query_string {}
            }
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
        statement {
          size_constraint_statement {
            comparison_operator = "GT"
            size                = 4096
            field_to_match {
              single_header {
                name = "authorization"
              }
            }
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "size-limits"
      sampled_requests_enabled   = true
    }
  }

  # ---------- 9: Bot Control (opcional) ----------
  dynamic "rule" {
    for_each = var.enable_bot_control ? [1] : []
    content {
      name     = "aws-bot-control"
      priority = 9
      override_action {
        count {} # fase 1: observar 2 semanas; fase 2: bloquear categorias confirmadas pelos logs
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
        limit                 = var.rate_limits.key_lookup_per_ip
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
        scope_down_statement {
          byte_match_statement {
            search_string         = var.key_lookup_path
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
        limit                 = var.rate_limits.key_lookup_per_credential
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
            search_string         = var.key_lookup_path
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

  # ---------- 12: origem fora do Brasil ----------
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
        limit                 = var.rate_limits.non_br_per_ip
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
        scope_down_statement {
          and_statement {
            statement {
              not_statement {
                statement {
                  geo_match_statement {
                    country_codes = ["BR"]
                  }
                }
              }
            }
            statement {
              not_statement {
                statement {
                  ip_set_reference_statement {
                    arn = aws_wafv2_ip_set.private_networks.arn
                  }
                }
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

  # ---------- 13: cabeçalho de mTLS forjado (só em listener sem mTLS) ----------
  # A API confia no certificado que o ALB repassa em X-Amzn-Mtls-*. Um cabeçalho forjado pelo
  # cliente, com um token roubado, burlaria o vínculo token-certificado (RFC 8705). Testado no
  # laboratório: o ALB já descarta esses cabeçalhos vindos do cliente (nem o WAF nem a API os
  # recebem). Esta regra é a segunda camada, caso esse comportamento mude ou haja outro proxy.
  dynamic "rule" {
    for_each = var.block_mtls_header_spoofing ? [1] : []
    content {
      name     = "block-spoofed-mtls-header"
      priority = 13
      action {
        block {
          custom_response {
            response_code            = 403
            custom_response_body_key = "forbidden"
          }
        }
      }
      statement {
        or_statement {
          dynamic "statement" {
            for_each = ["x-amzn-mtls-clientcert-leaf", "x-amzn-mtls-clientcert", "x-amzn-mtls-clientcert-subject"]
            content {
              size_constraint_statement {
                comparison_operator = "GE"
                size                = 0
                field_to_match {
                  single_header {
                    name = statement.value
                  }
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
          }
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "block-spoofed-mtls-header"
        sampled_requests_enabled   = true
      }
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
        limit                 = var.rate_limits.global_per_ip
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
    metric_name                = var.name
    sampled_requests_enabled   = true
  }
}

resource "aws_wafv2_web_acl_association" "alb" {
  count        = var.associate_alb ? 1 : 0
  resource_arn = var.alb_arn
  web_acl_arn  = aws_wafv2_web_acl.this.arn
}

# ---------- Logs (evidência + investigação) ----------
resource "aws_cloudwatch_log_group" "this" {
  name              = "aws-waf-logs-${var.name}" # prefixo obrigatório
  retention_in_days = var.log_retention_days
  kms_key_id        = local.kms_key_arn
}

resource "aws_cloudwatch_log_resource_policy" "this" {
  policy_name = "${var.name}-waf-logs"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "delivery.logs.amazonaws.com" }
      Action    = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource  = "${aws_cloudwatch_log_group.this.arn}:*"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:${data.aws_partition.current.partition}:logs:${var.region}:${data.aws_caller_identity.current.account_id}:*" }
      }
    }]
  })
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  resource_arn            = aws_wafv2_web_acl.this.arn
  log_destination_configs = [aws_cloudwatch_log_group.this.arn]
  redacted_fields {
    single_header {
      name = "authorization" # credencial nunca vai para log
    }
  }
  depends_on = [aws_cloudwatch_log_resource_policy.this]
}

# ---------- Alarmes -> runbook (docs/runbook-incidente-pix.md) ----------
resource "aws_cloudwatch_metric_alarm" "blocked" {
  for_each = {
    "rate-key-lookup-ip"         = 50
    "rate-key-lookup-credential" = 20
    "rate-global-ip"             = 200
    "block-attack-tools-ua"      = 10
    "allow-only-key-lookup"      = 100
  }
  alarm_name          = "${var.name}-${each.key}"
  alarm_description   = "Possível enumeração/automação na API Pix. Seguir docs/runbook-incidente-pix.md."
  namespace           = "AWS/WAFV2"
  metric_name         = "BlockedRequests"
  dimensions          = { WebACL = aws_wafv2_web_acl.this.name, Rule = each.key, Region = var.region }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = each.value
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arn == "" ? [] : [var.alarm_topic_arn]
}

# Clientes HTTP genéricos em count: alarme de volume dispara a decisão de virar "block".
resource "aws_cloudwatch_metric_alarm" "http_clients_counted" {
  alarm_name          = "${var.name}-http-client-tools-ua"
  alarm_description   = "Volume alto de curl/scripts na API Pix. Avaliar http_client_ua_action=block (runbook)."
  namespace           = "AWS/WAFV2"
  metric_name         = var.http_client_ua_action == "block" ? "BlockedRequests" : "CountedRequests"
  dimensions          = { WebACL = aws_wafv2_web_acl.this.name, Rule = "http-client-tools-ua", Region = var.region }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 100
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arn == "" ? [] : [var.alarm_topic_arn]
}
