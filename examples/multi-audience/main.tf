# Two audiences with different reach. Platform engineers can reach the VPC and a peered network,
# developers can reach only the VPC and only members of one IdP group may connect.

variable "vpc_id" {
  description = "VPC the endpoints join."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets to associate with each endpoint."
  type        = list(string)
}

variable "server_certificate_arn" {
  description = "ACM certificate the endpoints present."
  type        = string
}

variable "platform_saml_provider_arn" {
  description = "IAM SAML provider for the platform audience."
  type        = string
}

variable "developers_saml_provider_arn" {
  description = "IAM SAML provider for the developers audience."
  type        = string
}

variable "developers_group_id" {
  description = "ID of the IdP group allowed to use the developers endpoint."
  type        = string
}

module "client_vpn" {
  # In your own code, use the Git source with a tag:
  # source = "github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=v0.1.0"
  source = "../../terraform/modules/client-vpn"

  name                   = "example"
  vpc_id                 = var.vpc_id
  subnet_ids             = var.subnet_ids
  server_certificate_arn = var.server_certificate_arn

  audiences = {
    platform = {
      client_cidr           = "10.100.0.0/22"
      saml_provider_arn     = var.platform_saml_provider_arn
      destinations          = ["172.16.0.0/16"] # a peered VPC
      session_timeout_hours = 12
    }

    developers = {
      client_cidr           = "10.100.4.0/22"
      saml_provider_arn     = var.developers_saml_provider_arn
      saml_group_id         = var.developers_group_id
      session_timeout_hours = 8
    }
  }
}

output "endpoint_ids" {
  description = "Endpoint ID of each audience."
  value       = module.client_vpn.endpoint_ids
}

output "security_group_ids" {
  description = "Security group ID of each audience."
  value       = module.client_vpn.security_group_ids
}
