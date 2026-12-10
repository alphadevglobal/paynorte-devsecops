variable "region" {
  type    = string
  default = "sa-east-1"
}

variable "dd_site" {
  description = "Site da organização Datadog (ex.: datadoghq.com, us3.datadoghq.com, us5.datadoghq.com)"
  type        = string
  default     = "datadoghq.com"
}

variable "dd_api_key_secret" {
  description = "Nome do segredo (texto puro) com a API key do Datadog"
  type        = string
  default     = "paynorte/datadog/api-key"
}

variable "dd_app_key_secret" {
  description = "Nome do segredo (texto puro) com a Application key do Datadog (usada só pelo Terraform)"
  type        = string
  default     = "paynorte/datadog/app-key"
}

variable "forwarder_version" {
  description = "Versão fixa do Datadog Forwarder (template CloudFormation oficial)"
  type        = string
  default     = "5.4.20"
}

variable "log_groups" {
  description = "Log groups encaminhados ao Datadog (WAF e Flow Logs do laboratório)"
  type        = list(string)
  default     = ["aws-waf-logs-paynorte-lab-pix-api", "aws-waf-logs-paynorte-lab-pix-api-publica", "/paynorte/lab/vpc-flow-logs"]
}

variable "env" {
  type    = string
  default = "lab"
}
