output "server_certificate_arn" {
  description = "ARN of the imported server certificate."
  value       = data.aws_acm_certificate.server.arn
}

output "saml_provider_arns" {
  description = "SAML provider ARNs, keyed <audience>-client or <audience>-portal."
  value       = { for name, provider in aws_iam_saml_provider.audience_app : name => provider.arn }
}

output "log_group_names" {
  description = "Connection log group for each audience."
  value       = { for name, group in aws_cloudwatch_log_group.vpn : name => group.name }
}
