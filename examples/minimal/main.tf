# One audience, one subnet, split tunnel. Replace the values in the variables below.

variable "vpc_id" {
  description = "VPC the endpoints join."
  type        = string
}

variable "subnet_id" {
  description = "Subnet to associate with the endpoint."
  type        = string
}

variable "server_certificate_arn" {
  description = "ACM certificate the endpoints present."
  type        = string
}

variable "saml_provider_arn" {
  description = "IAM SAML provider of the identity provider app."
  type        = string
}

module "client_vpn" {
  # In your own code, use the Git source with a tag:
  # source = "github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=v0.1.0"
  source = "../../terraform/modules/client-vpn"

  name                   = "example"
  vpc_id                 = var.vpc_id
  subnet_ids             = [var.subnet_id]
  server_certificate_arn = var.server_certificate_arn

  audiences = {
    staff = {
      client_cidr       = "10.100.0.0/22"
      saml_provider_arn = var.saml_provider_arn
    }
  }
}

output "endpoint_ids" {
  description = "Endpoint ID of each audience."
  value       = module.client_vpn.endpoint_ids
}
