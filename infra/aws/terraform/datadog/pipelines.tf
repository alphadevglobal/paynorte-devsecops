# Normaliza os logs do WAF que chegam pelo Forwarder (source:cloudwatch, campos crus da AWS)
# para os atributos padrão do Datadog. Sem isso, painéis e investigação não conseguem agrupar
# por IP de origem nem por User-Agent (que vem dentro do array httpRequest.headers).
resource "datadog_logs_custom_pipeline" "waf" {
  name       = "PayNorte · AWS WAF (API Pix)"
  is_enabled = true
  filter {
    query = "@aws.awslogs.logGroup:aws-waf-logs-*"
  }

  processor {
    attribute_remapper {
      name                 = "IP de origem -> network.client.ip"
      is_enabled           = true
      sources              = ["httpRequest.clientIp"]
      source_type          = "attribute"
      target               = "network.client.ip"
      target_type          = "attribute"
      preserve_source      = true
      override_on_conflict = false
    }
  }

  processor {
    array_processor {
      name       = "User-Agent do array de cabeçalhos -> http.useragent"
      is_enabled = true
      operation {
        select {
          source           = "httpRequest.headers"
          target           = "http.useragent"
          filter           = "name:(user-agent OR User-Agent)"
          value_to_extract = "value"
        }
      }
    }
  }

  processor {
    attribute_remapper {
      name                 = "Regra terminal -> waf.rule"
      is_enabled           = true
      sources              = ["terminatingRuleId"]
      source_type          = "attribute"
      target               = "waf.rule"
      target_type          = "attribute"
      preserve_source      = true
      override_on_conflict = false
    }
  }

  processor {
    service_remapper {
      name       = "Serviço aws-waf"
      is_enabled = true
      sources    = ["httpSourceName"]
    }
  }
}
