variable "region" {
  type    = string
  default = "sa-east-1"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "kubernetes_version" {
  description = "Versão em suporte padrão no EKS (confirmar com aws eks describe-cluster-versions)"
  type        = string
  default     = "1.35"
}

variable "eks_admin_role_arns" {
  type    = list(string)
  default = []
}

variable "eks_viewer_role_arns" {
  type    = list(string)
  default = []
}

variable "node_instance_types" {
  type    = list(string)
  default = ["m6i.large"]
}
