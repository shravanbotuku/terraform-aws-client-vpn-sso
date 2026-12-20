output "server_certificate_arn" {
  description = "ARN of the imported server certificate. Check its expiry with scripts/check-expiry.sh."
  value       = data.aws_acm_certificate.server.arn
}

output "saml_provider_arns" {
  description = "IAM SAML provider ARN of each identity provider app, keyed <audience>-client or <audience>-portal."
  value       = { for k, p in aws_iam_saml_provider.this : k => p.arn }
}
