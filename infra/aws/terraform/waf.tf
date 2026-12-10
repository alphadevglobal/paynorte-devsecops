# Problema 5: API Pix pública sofrendo bots e enumeração de chaves, sem WAF.
# Regras em modules/waf (gerenciadas AWS + personalizadas: alavanca de User-Agent para
# incidente, modelo positivo da rota, limites de tamanho e rate limits por IP/credencial).
# O laboratório (infra/aws/terraform/lab) usa o mesmo módulo associado ao ALB interno.
module "waf" {
  count  = var.enable_waf ? 1 : 0
  source = "./modules/waf"

  region             = var.region
  alb_arn            = var.waf_alb_arn
  associate_alb      = var.waf_alb_arn != ""
  logs_kms_key_arn   = var.logs_kms_key_arn
  alarm_topic_arn    = var.security_alerts_topic_arn
  enable_bot_control = true
}
