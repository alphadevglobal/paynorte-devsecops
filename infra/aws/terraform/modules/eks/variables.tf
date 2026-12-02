variable "name" {
  type = string
}

variable "environment" {
  type = string
}

variable "kubernetes_version" {
  description = "Use uma versão em suporte padrão do EKS (aws eks describe-cluster-versions)"
  type        = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "logs_kms_key_arn" {
  type = string
}

variable "log_retention_days" {
  type    = number
  default = 365
}

variable "admin_role_arns" {
  description = "Roles com admin do cluster (ex.: break-glass); sessão curta e com aprovação"
  type        = list(string)
  default     = []
}

variable "viewer_role_arns" {
  description = "Roles só de leitura no cluster (ex.: ProdOperator, SecurityAudit)"
  type        = list(string)
  default     = []
}

variable "node_instance_types" {
  type    = list(string)
  default = ["m6i.large"]
}

variable "node_min" {
  type    = number
  default = 2
}

variable "node_desired" {
  type    = number
  default = 3
}

variable "node_max" {
  type    = number
  default = 6
}

variable "node_disk_gb" {
  type    = number
  default = 50
}
