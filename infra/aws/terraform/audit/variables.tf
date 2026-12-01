variable "region" {
  type    = string
  default = "sa-east-1"
}

variable "environment" {
  type    = string
  default = "management"
}

variable "alert_email" {
  description = "E-mail que recebe alertas de segurança e de orçamento"
  type        = string
  sensitive   = true
}

variable "monthly_budget_usd" {
  description = "Orçamento mensal; alerta em 80% (real) e 100% (previsto)"
  type        = number
  default     = 30
}

variable "enable_audit_baseline" {
  description = "CloudTrail da organização, Config, GuardDuty, Security Hub, Access Analyzer"
  type        = bool
  default     = true
}
