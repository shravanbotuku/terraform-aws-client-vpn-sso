output "endpoint_ids" {
  description = "Endpoint ID for each audience."
  value       = { for name, endpoint in aws_ec2_client_vpn_endpoint.audience : name => endpoint.id }
}

output "security_group_ids" {
  description = "Security group ID for each audience. Allow it on the resources the audience should reach."
  value       = { for name, sg in aws_security_group.vpn_endpoint : name => sg.id }
}

output "log_group_names" {
  description = "Connection log group for each audience."
  value       = { for name in keys(var.audiences) : name => local.log_destinations[name].group }
}
