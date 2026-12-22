data "aws_vpc" "this" {
  id = var.vpc_id
}

locals {
  vpc_cidr = data.aws_vpc.this.cidr_block

  # Use an existing log group when one is given, otherwise the one this module creates.
  log_group_names = {
    for name in keys(var.audiences) :
    name => try(var.existing_log_group_names[name], aws_cloudwatch_log_group.this[name].name)
  }

  # The networks each audience can reach. The VPC is always one of them.
  networks = {
    for name, audience in var.audiences : name => distinct(concat(
      [local.vpc_cidr],
      audience.destinations,
      audience.split_tunnel ? [] : ["0.0.0.0/0"],
    ))
  }

  # One subnet association per audience and subnet.
  associations = merge([
    for name in keys(var.audiences) : {
      for subnet in var.subnet_ids : "${name}:${subnet}" => { audience = name, subnet = subnet }
    }
  ]...)

  # One authorization rule per audience and network.
  authorizations = merge([
    for name, networks in local.networks : {
      for cidr in networks : "${name}:${cidr}" => { audience = name, cidr = cidr }
    }
  ]...)

  # One route per network and subnet. The VPC is skipped: AWS adds that route
  # itself when the subnet is associated, and adding it again fails.
  routes = merge([
    for key, rule in local.authorizations : {
      for subnet in var.subnet_ids : "${key}:${subnet}" => merge(rule, { subnet = subnet })
    } if rule.cidr != local.vpc_cidr
  ]...)

  # One egress rule per network and port.
  egress_rules = merge([
    for key, rule in local.authorizations : {
      for port in var.audiences[rule.audience].egress :
      "${key}:${port.protocol}/${port.from_port}-${port.to_port}" => merge(rule, port)
    }
  ]...)
}

resource "aws_cloudwatch_log_group" "this" {
  for_each = { for name, audience in var.audiences : name => audience if !contains(keys(var.existing_log_group_names), name) }

  name              = "${var.log_group_prefix}/${var.name}-${each.key}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn
}

# The stream is created here, not by AWS, so the endpoint can be moved to another log group.
# If AWS makes the stream itself, it keeps the old stream name when the group changes, and the update fails.
resource "aws_cloudwatch_log_stream" "this" {
  for_each = var.audiences

  name           = "connections"
  log_group_name = local.log_group_names[each.key]
}

# Traffic from VPN clients reaches the VPC from the endpoint's network
# interface, so targets should allow this security group, not the client CIDR.
resource "aws_security_group" "this" {
  for_each = var.audiences

  name        = "${var.name}-${each.key}-vpn"
  description = "Client VPN endpoint for ${each.key}"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-${each.key}-vpn" }
}

resource "aws_vpc_security_group_egress_rule" "this" {
  for_each = local.egress_rules

  security_group_id = aws_security_group.this[each.value.audience].id
  cidr_ipv4         = each.value.cidr
  ip_protocol       = each.value.protocol
  from_port         = each.value.from_port
  to_port           = each.value.to_port
  description       = "${each.value.protocol} ${each.value.from_port}-${each.value.to_port} to ${each.value.cidr}"
}

resource "aws_ec2_client_vpn_endpoint" "this" {
  for_each = var.audiences

  description            = "${var.name}-${each.key}"
  server_certificate_arn = var.server_certificate_arn
  client_cidr_block      = each.value.client_cidr
  vpc_id                 = var.vpc_id
  security_group_ids     = [aws_security_group.this[each.key].id]
  split_tunnel           = each.value.split_tunnel
  session_timeout_hours  = each.value.session_timeout_hours
  self_service_portal    = each.value.portal_saml_provider_arn == null ? "disabled" : "enabled"

  # The VPC resolver (VPC base address + 2) is needed for private DNS names,
  # like a private EKS endpoint, to resolve over the VPN.
  dns_servers = coalesce(each.value.dns_servers, [cidrhost(local.vpc_cidr, 2)])

  authentication_options {
    type                           = "federated-authentication"
    saml_provider_arn              = each.value.saml_provider_arn
    self_service_saml_provider_arn = each.value.portal_saml_provider_arn
  }

  connection_log_options {
    enabled               = true
    cloudwatch_log_group  = local.log_group_names[each.key]
    cloudwatch_log_stream = aws_cloudwatch_log_stream.this[each.key].name
  }

  client_login_banner_options {
    enabled     = var.banner_text != null
    banner_text = var.banner_text
  }

  tags = { Name = "${var.name}-${each.key}" }
}

resource "aws_ec2_client_vpn_network_association" "this" {
  for_each = local.associations

  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this[each.value.audience].id
  subnet_id              = each.value.subnet
}

resource "aws_ec2_client_vpn_authorization_rule" "this" {
  for_each = local.authorizations

  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this[each.value.audience].id
  target_network_cidr    = each.value.cidr

  # Either one group is allowed, or every signed-in user. AWS takes only one
  # of these two settings, so the other is left null.
  access_group_id      = var.audiences[each.value.audience].saml_group_id
  authorize_all_groups = var.audiences[each.value.audience].saml_group_id == null ? true : null

  # These calls are slow, and the default timeouts are often too short.
  timeouts {
    create = "10m"
    delete = "10m"
  }

  depends_on = [aws_ec2_client_vpn_network_association.this]
}

resource "aws_ec2_client_vpn_route" "this" {
  for_each = local.routes

  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this[each.value.audience].id
  destination_cidr_block = each.value.cidr
  target_vpc_subnet_id   = each.value.subnet

  timeouts {
    create = "10m"
    delete = "10m"
  }

  depends_on = [aws_ec2_client_vpn_network_association.this]
}
