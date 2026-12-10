variable "region" {
  type    = string
  default = "sa-east-1"
}

variable "allowed_regions" {
  description = "Regiões onde as contas de workload podem criar recursos regionais"
  type        = list(string)
  default     = ["sa-east-1"]
}

variable "workload_account_id" {
  description = "ID da conta de workload a mover para a OU Workloads"
  type        = string
}

variable "workload_account_name" {
  type = string
}

variable "workload_account_email" {
  type      = string
  sensitive = true
}

variable "identity_account_id" {
  description = "ID da conta Identity Delegated Admin (criada pela AWS)"
  type        = string
}

variable "aws_region_policy_id" {
  description = "ID da SCP AdvancedModeRegionRestrictionSecurityControlPolicy criada pela AWS"
  type        = string
}

variable "break_glass_role_arns" {
  description = "Padrões de ARN de roles de emergência isentas dos Denies (vazio = nenhuma)"
  type        = list(string)
  default     = []
}
