variable "name" {
  type = string
}

variable "cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "az_count" {
  description = "Zonas de disponibilidade (produção: 3)"
  type        = number
  default     = 3
}

variable "single_nat_gateway" {
  description = "Um NAT para todas as AZs (economia em dev); produção usa um por AZ"
  type        = bool
  default     = false
}

variable "flow_logs_retention_days" {
  type    = number
  default = 365
}

variable "logs_kms_key_arn" {
  description = "Chave KMS dos logs (Flow Logs)"
  type        = string
}

variable "enable_interface_endpoints" {
  description = "Endpoints privados (custo por endpoint e por AZ)"
  type        = bool
  default     = true
}

variable "interface_endpoints" {
  type    = list(string)
  default = ["ecr.api", "ecr.dkr", "sts", "logs", "secretsmanager", "eks-auth"]
}
