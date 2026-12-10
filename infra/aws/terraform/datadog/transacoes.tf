# Transações Pix em tempo real (laboratório): métricas derivadas dos logs de auditoria da API,
# painel e detecções de negócio. Os logs não têm PII: chave em hash, valor e resultado.

# Métricas a partir dos logs: valem desde a criação e não dependem de facet no índice.
resource "datadog_logs_metric" "payment_amount" {
  name = "pix.payment.amount"
  compute {
    aggregation_type = "distribution"
    path             = "@amount"
  }
  filter {
    query = "service:pix-api @event:pix.payment -@outcome:REPLAYED"
  }
  group_by {
    path     = "@outcome"
    tag_name = "outcome"
  }
  group_by {
    path     = "@client_id"
    tag_name = "client_id"
  }
}

resource "datadog_logs_metric" "payment_duration" {
  name = "pix.payment.duration"
  compute {
    aggregation_type = "distribution"
    path             = "@duration_ms"
  }
  filter {
    query = "service:pix-api @event:pix.payment @outcome:(SETTLED OR HELD_FOR_REVIEW)"
  }
  group_by {
    path     = "@client_id"
    tag_name = "client_id"
  }
}

resource "datadog_dashboard_json" "pix_transactions" {
  dashboard = file("${path.module}/../../../../observability/datadog/dashboard-pix-transacoes.json")
}

resource "datadog_monitor" "payment_unknown_keys" {
  name    = "[Pix] Pagamentos para chaves inexistentes por cliente"
  type    = "log alert"
  query   = "logs(\"service:pix-api @event:pix.payment @outcome:KEY_NOT_FOUND\").index(\"*\").rollup(\"count\").by(\"@client_id\").last(\"5m\") > 15"
  message = <<-EOT
    Cliente {{[@client_id].name}} tentou {{value}} pagamentos para chaves inexistentes em 5 minutos.
    Pagamento direto sem consulta prévia, em volume, é varredura da base por outro caminho.
    Mesmo tratamento da enumeração: notebook de investigação e avaliação do certificado do cliente.
    ${local.runbook}
  EOT
  monitor_thresholds {
    warning  = 8
    critical = 15
  }
  priority = 2
  tags     = local.tags
}

resource "datadog_monitor" "payment_held_spike" {
  name    = "[Pix] Pico de pagamentos retidos pela antifraude"
  type    = "log alert"
  query   = "logs(\"service:pix-api @event:pix.payment @outcome:HELD_FOR_REVIEW\").index(\"*\").rollup(\"count\").last(\"15m\") > 20"
  message = <<-EOT
    {{value}} pagamentos retidos para análise em 15 minutos (normal: poucos por hora).
    Pode ser golpe em andamento (conta laranja recebendo) ou regra calibrada errado.
    Acionar a mesa de fraude; ver no painel "Transações em tempo real" quais PSPs e chaves.
  EOT
  monitor_thresholds {
    warning  = 10
    critical = 20
  }
  priority = 3
  tags     = local.tags
}
