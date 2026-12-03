# Detecções da API Pix. Cada mensagem aponta o runbook; o canal de notificação (@slack,
# @pagerduty, @opsgenie do SOC) é configurado na organização e acrescentado aqui.
locals {
  runbook = "Runbook: https://github.com/alphadevglobal/paynorte-devsecops/blob/main/docs/runbook-incidente-pix.md"
  tags    = ["service:pix-api", "env:${var.env}", "team:pix", "managed-by:terraform"]
}

resource "datadog_monitor" "enumeration_by_client" {
  name    = "[Pix] Enumeração de chaves por cliente (consultas a chaves inexistentes)"
  type    = "log alert"
  query   = "logs(\"service:pix-api @event:pix.key.lookup @outcome:NOT_FOUND\").index(\"*\").rollup(\"count\").by(\"@client_id\").last(\"5m\") > 30"
  message = <<-EOT
    Cliente {{@client_id.name}} consultou {{value}} chaves inexistentes em 5 minutos.
    Padrão típico de varredura da base de chaves (Manual de Segurança do SFN, vol. II, 6.6).
    1. Abrir o notebook "Investigação: enumeração de chaves Pix".
    2. Confirmar o cliente e o certificado (mTLS) usados; avaliar revogação.
    3. Preservar evidências (retenção de 10 anos para incidente, seção 7.4b).
    ${local.runbook}
  EOT
  monitor_thresholds {
    warning  = 15
    critical = 30
  }
  priority = 2
  tags     = local.tags
}

resource "datadog_monitor" "rate_limited" {
  name     = "[Pix] Cliente bloqueado pelo token bucket (429)"
  type     = "log alert"
  query    = "logs(\"service:pix-api @event:pix.key.lookup @outcome:RATE_LIMITED\").index(\"*\").rollup(\"count\").by(\"@client_id\").last(\"5m\") > 0"
  message  = "O limitador anti-enumeração bloqueou {{@client_id.name}}. Verificar se é integração legítima mal configurada ou automação. ${local.runbook}"
  priority = 3
  tags     = local.tags
}

resource "datadog_monitor" "mtls_rejections" {
  name     = "[Pix] Tentativas sem certificado de cliente (mTLS)"
  type     = "log alert"
  query    = "logs(\"service:pix-api \\\"sem certificado de cliente\\\"\").index(\"*\").rollup(\"count\").last(\"5m\") > 20"
  message  = "Volume alto de chamadas sem certificado chegando à API. Checar trust store do ALB e origem no WAF. ${local.runbook}"
  priority = 3
  tags     = local.tags
}

resource "datadog_monitor" "waf_blocks" {
  name    = "[Pix] WAF bloqueando automação/enumeração"
  type    = "metric alert"
  query   = "sum(last_5m):sum:aws.wafv2.blocked_requests{webacl:paynorte-lab-pix-api} by {rule}.as_count() > 50"
  message = <<-EOT
    Regra {{rule.name}} bloqueou {{value}} requisições em 5 minutos.
    Se for http-client-tools-ua em modo count, avaliar virar "block" (alavanca de incidente).
    ${local.runbook}
  EOT
  monitor_thresholds {
    warning  = 20
    critical = 50
  }
  priority = 2
  tags     = local.tags
}

resource "datadog_monitor" "no_healthy_target" {
  name     = "[Pix] API sem instância saudável no ALB"
  type     = "metric alert"
  query    = "max(last_5m):max:aws.applicationelb.un_healthy_host_count{name:paynorte-lab-pix-api} > 0"
  message  = "A API Pix está sem alvo saudável. Ver ArgoCD (sync/health) e eventos do pod. ${local.runbook}"
  priority = 1
  tags     = local.tags
}

resource "datadog_dashboard_json" "pix_security" {
  dashboard = file("${path.module}/../../../../observability/datadog/dashboard-pix-seguranca.json")
}
