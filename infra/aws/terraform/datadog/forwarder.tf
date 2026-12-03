# Datadog Forwarder (template oficial, versão FIXA) na conta de workload, sa-east-1.
# É o equivalente ao botão "Criar pilha" do console, só que revisado em PR e no state.
resource "aws_cloudformation_stack" "forwarder" {
  name         = "datadog-forwarder"
  template_url = "https://datadog-cloudformation-template.s3.amazonaws.com/aws/forwarder/${var.forwarder_version}.yaml"
  capabilities = ["CAPABILITY_IAM", "CAPABILITY_NAMED_IAM", "CAPABILITY_AUTO_EXPAND"]

  parameters = {
    DdApiKeySecretArn   = data.aws_secretsmanager_secret.dd_api.arn # chave nunca passa como parâmetro
    DdSite              = var.dd_site
    DdTags              = "env:${var.env},org:paynorte"
    ReservedConcurrency = "" # conta nova tem limite de 10 execuções; reservar estoura o mínimo de 10 livres
    LogRetentionInDays  = "90"
    # LGPD (minimização): mascara CPF/CNPJ antes de o log sair do Brasil
    DdScrubbingRule            = "\\b\\d{3}\\.?\\d{3}\\.?\\d{3}-?\\d{2}\\b|\\b\\d{2}\\.?\\d{3}\\.?\\d{3}/?\\d{4}-?\\d{2}\\b"
    DdScrubbingRuleReplacement = "[DOC-MASCARADO]"
  }
}

data "aws_cloudwatch_log_group" "sources" {
  for_each = toset(var.log_groups)
  name     = each.value
}

resource "aws_lambda_permission" "logs" {
  for_each      = data.aws_cloudwatch_log_group.sources
  statement_id  = "cwlogs-${substr(sha1(each.key), 0, 12)}"
  action        = "lambda:InvokeFunction"
  function_name = aws_cloudformation_stack.forwarder.outputs["DatadogForwarderArn"]
  principal     = "logs.${var.region}.amazonaws.com"
  source_arn    = "${each.value.arn}:*"
}

resource "aws_cloudwatch_log_subscription_filter" "to_datadog" {
  for_each        = data.aws_cloudwatch_log_group.sources
  name            = "datadog-forwarder"
  log_group_name  = each.value.name
  filter_pattern  = ""
  destination_arn = aws_cloudformation_stack.forwarder.outputs["DatadogForwarderArn"]
  depends_on      = [aws_lambda_permission.logs]
}
