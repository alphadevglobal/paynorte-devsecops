variable "region" {
  type    = string
  default = "sa-east-1"
}

variable "vpc_cidr" {
  description = "CIDR da VPC do laboratório (o mesmo usado na NetworkPolicy do overlay aws)"
  type        = string
  default     = "10.40.0.0/16"
}

variable "instance_type" {
  type    = string
  default = "t3.medium"
}

variable "k3s_version" {
  description = "Versão do k3s (mesma minor do EKS de produção)"
  type        = string
  default     = "v1.36.6+k3s1"
}

variable "argocd_version" {
  type    = string
  default = "v3.6.3"
}

variable "git_repo_url" {
  type    = string
  default = "https://github.com/alphadevglobal/paynorte-devsecops.git"
}

variable "alb_certificate_arn" {
  description = "Certificado do ALB importado no ACM por scripts/lab-secrets.sh (a chave privada não passa pelo Terraform)"
  type        = string
}

variable "client_ca_pem_path" {
  description = "CA que emite os certificados de cliente (trust store do mTLS no ALB)"
  type        = string
  default     = "../../../../.secrets/mtls/ca.crt"
}

variable "http_client_ua_action" {
  description = "Lab em \"block\" para demonstrar a alavanca de incidente (curl bloqueado no WAF)"
  type        = string
  default     = "block"
}

variable "secrets_prefix" {
  description = "Prefixo dos segredos no Secrets Manager (criados por scripts/lab-secrets.sh)"
  type        = string
  default     = "paynorte/lab"
}

variable "dd_site" {
  description = "Site da organização Datadog"
  type        = string
  default     = "datadoghq.com"
}

variable "dd_chart_version" {
  description = "Versão fixa do Helm chart do Datadog"
  type        = string
  default     = "3.276.0"
}
