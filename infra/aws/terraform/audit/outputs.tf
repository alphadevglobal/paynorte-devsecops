output "audit_bucket" {
  value = var.enable_audit_baseline ? aws_s3_bucket.audit[0].id : null
}

output "security_alerts_topic_arn" {
  description = "Usar como security_alerts_topic_arn no módulo de workload"
  value       = var.enable_audit_baseline ? aws_sns_topic.security_alerts[0].arn : null
}

output "organization_trail_arn" {
  value = var.enable_audit_baseline ? aws_cloudtrail.main[0].arn : null
}
