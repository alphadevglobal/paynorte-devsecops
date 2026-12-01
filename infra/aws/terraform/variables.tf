variable "region" {
  description = "Região principal (dados de pagamento ficam no Brasil)"
  type        = string
  default     = "sa-east-1"
}

variable "environment" {
  type    = string
  default = "shared"
}

variable "github_owner" {
  description = "Usuário/organização do GitHub dono do repositório"
  type        = string
}

variable "github_repo" {
  description = "Nome do repositório"
  type        = string
  default     = "paynorte-devsecops"
}

variable "alert_email" {
  description = "E-mail que recebe alertas de segurança (WAF, GuardDuty, custo)"
  type        = string
}

variable "monthly_budget_usd" {
  description = "Orçamento mensal; alerta em 80% e 100%"
  type        = number
  default     = 30
}

# ---- Liga/desliga por custo e por pré-requisito ----
variable "enable_audit_baseline" {
  description = "CloudTrail, Config, GuardDuty, Security Hub, Access Analyzer"
  type        = bool
  default     = true
}

variable "enable_waf" {
  description = "Web ACL da API Pix (custo fixo ~US$ 20/mês com Bot Control). Precisa de um ALB para associar."
  type        = bool
  default     = false
}

variable "waf_alb_arn" {
  description = "ARN do ALB da API Pix para associar a Web ACL (vazio = não associa)"
  type        = string
  default     = ""
}

variable "enable_org_guardrails" {
  description = "SCPs (exige AWS Organizations e conta de gerenciamento)"
  type        = bool
  default     = false
}

variable "workloads_ou_id" {
  description = "OU onde ficam as contas dev/hml/prod (alvo das SCPs)"
  type        = string
  default     = ""
}

variable "enable_identity_center" {
  description = "Permission sets do IAM Identity Center (exige instância de organização)"
  type        = bool
  default     = false
}
