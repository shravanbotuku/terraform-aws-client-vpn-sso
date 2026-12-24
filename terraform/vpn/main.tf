module "client_vpn" {
  source = "../modules/client-vpn"

  name_prefix            = local.name_prefix
  vpc_id                 = data.aws_vpc.platform.id
  subnet_ids             = [for subnet in data.aws_subnet.vpn : subnet.id]
  server_certificate_arn = data.aws_acm_certificate.server.arn
  banner_text            = "Authorized use only. Connections are logged."

  existing_log_destinations = {
    for name, group in data.aws_cloudwatch_log_group.vpn : name => { group = group.name, stream = "connections" }
  }

  audiences = {
    for name, audience in var.audiences : name => {
      client_cidr              = audience.client_cidr
      split_tunnel             = audience.split_tunnel
      session_timeout_hours    = audience.session_timeout_hours
      destinations             = audience.destinations
      dns_servers              = audience.dns_servers
      saml_group_id            = audience.saml_group_id
      egress                   = audience.egress
      saml_provider_arn        = data.aws_iam_saml_provider.client[name].arn
      portal_saml_provider_arn = audience.portal ? data.aws_iam_saml_provider.portal[name].arn : null
    }
  }
}

# Lets the audience reach the private EKS API. This rule is removed again
# when the VPN is destroyed, so the cluster is left as it was.
resource "aws_vpc_security_group_ingress_rule" "eks_api" {
  for_each = { for name, audience in var.audiences : name => audience if audience.eks_api_access }

  security_group_id            = data.aws_eks_cluster.platform.vpc_config[0].cluster_security_group_id
  referenced_security_group_id = module.client_vpn.security_group_ids[each.key]
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  description                  = "EKS API from Client VPN (${each.key})"
}
