output "forwarder_arn" {
  value = aws_cloudformation_stack.forwarder.outputs["DatadogForwarderArn"]
}

output "dashboard_url" {
  value = datadog_dashboard_json.pix_security.url
}

output "transactions_dashboard_url" {
  value = datadog_dashboard_json.pix_transactions.url
}
