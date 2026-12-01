output "github_actions_role_arn" {
  description = "Cadastrar como variável AWS_ROLE_ARN no repositório GitHub"
  value       = aws_iam_role.github_ecr_push.arn
}

output "ecr_repository_url" {
  value = aws_ecr_repository.pix_api.repository_url
}

output "audit_bucket" {
  value = var.enable_audit_baseline ? aws_s3_bucket.audit[0].id : null
}

output "waf_web_acl_arn" {
  value = var.enable_waf ? aws_wafv2_web_acl.pix[0].arn : null
}
