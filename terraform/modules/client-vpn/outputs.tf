output "endpoint_ids" {
  description = "Client VPN endpoint ID of each audience."
  value       = { for k, e in aws_ec2_client_vpn_endpoint.this : k => e.id }
}

output "security_group_ids" {
  description = "Security group of each audience's endpoint. Allow this group as a source on the resources it should reach."
  value       = { for k, sg in aws_security_group.this : k => sg.id }
}

output "log_group_names" {
  description = "CloudWatch log group of each audience's connection log."
  value       = { for k, g in aws_cloudwatch_log_group.this : k => g.name }
}

output "vpc_cidr" {
  description = "CIDR of the VPC the endpoints join."
  value       = local.vpc_cidr
}
