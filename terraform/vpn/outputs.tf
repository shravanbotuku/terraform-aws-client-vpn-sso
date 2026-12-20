output "endpoint_ids" {
  description = "Endpoint ID for each audience."
  value       = module.client_vpn.endpoint_ids
}

output "security_group_ids" {
  description = "Security group ID for each audience."
  value       = module.client_vpn.security_group_ids
}

output "log_group_names" {
  description = "Connection log group for each audience."
  value       = module.client_vpn.log_group_names
}
