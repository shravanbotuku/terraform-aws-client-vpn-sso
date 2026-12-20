output "server_certificate_arn" {
  description = "ARN of the imported server certificate."
  value       = data.aws_acm_certificate.server.arn
}

output "saml_provider_arns" {
  description = "SAML provider ARNs, keyed <audience>-client or <audience>-portal."
  value       = { for name, provider in aws_iam_saml_provider.this : name => provider.arn }
}
