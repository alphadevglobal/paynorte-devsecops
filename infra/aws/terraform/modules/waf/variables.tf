variable "name" {
  description = "Nome da Web ACL"
  type        = string
  default     = "paynorte-pix-api"
}

variable "region" {
  type = string
}

variable "alb_arn" {
  description = "ARN do ALB a proteger (vazio = não associa)"
  type        = string
  default     = ""
}

variable "associate_alb" {
  description = "Associa a Web ACL ao ALB (booleano conhecido no plan, independente do ARN)"
  type        = bool
  default     = false
}

variable "key_lookup_path" {
  description = "Prefixo da rota de consulta de chaves"
  type        = string
  default     = "/api/v1/pix/keys/"
}

variable "payment_path" {
  description = "Rota de pagamento: única que aceita POST (com corpo JSON de até 1 KB)"
  type        = string
  default     = "/api/v1/pix/payments"
}

variable "http_client_ua_action" {
  description = <<-EOT
    Ação para clientes HTTP genéricos (curl, python-requests, Go-http-client, wget...).
    "count" no dia a dia (só rotula e mede); "block" durante incidente de automação/enumeração.
    Trocar é um PR de uma linha, aplicado pelo pipeline em minutos.
  EOT
  type        = string
  default     = "count"
  validation {
    condition     = contains(["count", "block"], var.http_client_ua_action)
    error_message = "Use \"count\" ou \"block\"."
  }
}

variable "emergency_block_cidrs" {
  description = "IPs/CIDRs bloqueados em incidente (IOC confirmado). Revisar e esvaziar após o incidente."
  type        = list(string)
  default     = []
}

variable "enable_bot_control" {
  description = "Bot Control (gerenciado, ~US$ 10/mês + uso). Em COUNT na fase 1."
  type        = bool
  default     = true
}

variable "rate_limits" {
  description = "Limites por janela de 5 minutos"
  type = object({
    key_lookup_per_ip         = number
    key_lookup_per_credential = number
    non_br_per_ip             = number
    global_per_ip             = number
  })
  default = {
    key_lookup_per_ip         = 100
    key_lookup_per_credential = 300
    non_br_per_ip             = 50
    global_per_ip             = 2000
  }
}

variable "log_retention_days" {
  description = "Retenção dos logs do WAF. 731 dias = 2 anos (Manual de Segurança do SFN, vol. II, seção 7.4a)."
  type        = number
  default     = 731
}

variable "logs_kms_key_arn" {
  description = "Chave KMS dos logs (vazio = chave gerenciada)"
  type        = string
  default     = ""
}

variable "alarm_topic_arn" {
  description = "Tópico SNS para alarmes (vazio = sem notificação)"
  type        = string
  default     = ""
}

variable "block_mtls_header_spoofing" {
  description = "Bloqueia clientes que enviam cabeçalhos X-Amzn-Mtls-* (usar em listener sem mTLS)"
  type        = bool
  default     = false
}

variable "private_cidrs" {
  description = "Redes privadas (sem geolocalização) excluídas do limite de origem fora do Brasil"
  type        = list(string)
  default     = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
}
