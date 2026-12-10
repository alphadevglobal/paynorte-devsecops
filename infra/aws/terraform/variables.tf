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

# ---- Liga/desliga por custo e por pré-requisito ----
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

variable "enable_identity_center" {
  description = "Permission sets do IAM Identity Center (exige instância de organização)"
  type        = bool
  default     = false
}

variable "security_alerts_topic_arn" {
  description = "Tópico SNS de alertas criado pelo módulo audit/ (vazio = alarmes sem ação)"
  type        = string
  default     = ""
}

variable "logs_kms_key_arn" {
  description = "Chave KMS para criptografar logs do WAF (vazio = chave gerenciada pela AWS)"
  type        = string
  default     = ""
}

variable "github_owner_id" {
  description = "ID numérico do dono no GitHub, para o sub imutável do OIDC (vazio = formato por nome)"
  type        = string
  default     = ""
}

variable "github_repo_id" {
  description = "ID numérico do repositório no GitHub, para o sub imutável do OIDC (vazio = formato por nome)"
  type        = string
  default     = ""
}
