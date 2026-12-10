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
  name = "[Pix] WAF bloqueando automação/enumeração"
  # Pelos logs do WAF (chegam em segundos e trazem a regra); cobre as duas Web ACLs.
  type    = "log alert"
  query   = "logs(\"@aws.awslogs.logGroup:aws-waf-logs-* @action:BLOCK\").index(\"*\").rollup(\"count\").by(\"@waf.rule\").last(\"5m\") > 50"
  message = <<-EOT
    Regra {{[@waf.rule].name}} bloqueou {{value}} requisições em 5 minutos.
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

# Detecção em runtime (Falco no cluster). Equivalente open source ao runtime de um CNAPP/MDR.
resource "datadog_monitor" "falco_runtime" {
  name     = "[Runtime] Falco: evento crítico em container"
  type     = "log alert"
  query    = "logs(\"source:falco @priority:(Critical OR Alert OR Emergency)\").index(\"*\").rollup(\"count\").last(\"5m\") > 0"
  message  = <<-EOT
    Falco detectou {{value}} evento(s) crítico(s) em container nos últimos 5 minutos.
    1. Abrir os logs (source:falco) e identificar regra, pod, namespace e comando.
    2. Isolar o pod sem apagá-lo (NetworkPolicy de quarentena) e coletar evidências.
    3. Confirmar se a imagem é a assinada pelo pipeline (cosign) e reimplantar pelo ArgoCD.
    Playbook PB-04: https://github.com/alphadevglobal/paynorte-devsecops/blob/main/docs/resposta-incidentes/pb-04-runtime-container.md
  EOT
  priority = 1
  tags     = ["service:falco", "env:${var.env}", "team:seguranca", "managed-by:terraform"]
}

resource "datadog_dashboard_json" "pix_security" {
  dashboard = file("${path.module}/../../../../observability/datadog/dashboard-pix-seguranca.json")
}
