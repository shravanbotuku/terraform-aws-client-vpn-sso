data "aws_vpc" "this" {
  id = var.vpc_id
}

locals {
  vpc_cidr = data.aws_vpc.this.cidr_block

  # Networks each audience may reach besides its own VPC, plus the whole internet for a full tunnel.
  extra_destinations = {
    for k, a in var.audiences : k => toset(concat(
      [for d in a.destinations : d if d != local.vpc_cidr],
      a.split_tunnel ? [] : ["0.0.0.0/0"],
    ))
  }

  # AWS adds the route to the VPC's own CIDR itself when a subnet is associated, and rejects a second
  # one (InvalidClientVpnDuplicateRoute). So routes list only the extras.
  # Authorization rules are separate from routes and DO need the VPC CIDR. Building them from the
  # route set plus the VPC CIDR means the two can never drift apart.
  route_pairs = {
    for p in flatten([
      for k, dests in local.extra_destinations : [
        for pair in setproduct(var.subnet_ids, dests) : {
          key      = "${k}/${pair[0]}/${replace(pair[1], "/", "-")}"
          audience = k
          subnet   = pair[0]
          cidr     = pair[1]
        }
      ]
    ]) : p.key => p
  }

  authorization_pairs = {
    for p in flatten([
      for k, dests in local.extra_destinations : [
        for d in setunion(dests, toset([local.vpc_cidr])) : {
          key      = "${k}/${replace(d, "/", "-")}"
          audience = k
          cidr     = d
        }
      ]
    ]) : p.key => p
  }

  association_pairs = {
    for p in flatten([
      for k in keys(var.audiences) : [
        for s in var.subnet_ids : { key = "${k}/${s}", audience = k, subnet = s }
      ]
    ]) : p.key => p
  }

  # Egress of each endpoint's security group: every reachable network, on every allowed port.
  egress_pairs = {
    for p in flatten([
      for k, a in var.audiences : [
        for pair in setproduct(setunion(local.extra_destinations[k], toset([local.vpc_cidr])), a.egress) : {
          key       = "${k}/${replace(pair[0], "/", "-")}/${pair[1].protocol}-${pair[1].from_port}-${pair[1].to_port}"
          audience  = k
          cidr      = pair[0]
          protocol  = pair[1].protocol
          from_port = pair[1].from_port
          to_port   = pair[1].to_port
        }
      ]
    ]) : p.key => p
  }
}

# --- Logs: one group per audience, so "who connected" is one query -----------------------------------
resource "aws_cloudwatch_log_group" "this" {
  for_each = var.audiences

  name              = "${var.log_group_prefix}/${var.name}-${each.key}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn
}

# --- Security group: the identity of the audience inside the VPC -------------------------------------
# Client VPN gives each client the address of the endpoint's network interface in the subnet, so targets
# (for example the EKS cluster security group) allow THIS group, not an address range.
resource "aws_security_group" "this" {
  for_each = var.audiences

  name        = "${var.name}-${each.key}-vpn"
  description = "Client VPN endpoint of the ${each.key} audience"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-${each.key}-vpn" }
}

resource "aws_vpc_security_group_egress_rule" "this" {
  for_each = local.egress_pairs

  security_group_id = aws_security_group.this[each.value.audience].id
  cidr_ipv4         = each.value.cidr
  ip_protocol       = each.value.protocol
  from_port         = each.value.from_port
  to_port           = each.value.to_port
  description       = "${each.value.protocol} ${each.value.from_port}-${each.value.to_port} to ${each.value.cidr}"
}

# --- Endpoints ---------------------------------------------------------------------------------------
resource "aws_ec2_client_vpn_endpoint" "this" {
  for_each = var.audiences

  description            = "${var.name} ${each.key}"
  server_certificate_arn = var.server_certificate_arn
  client_cidr_block      = each.value.client_cidr
  vpc_id                 = var.vpc_id
  security_group_ids     = [aws_security_group.this[each.key].id]
  split_tunnel           = each.value.split_tunnel
  session_timeout_hours  = each.value.session_timeout_hours
  self_service_portal    = each.value.portal_saml_provider_arn == null ? "disabled" : "enabled"

  # The VPC resolver is the VPC CIDR base plus 2. Without it, private zones (such as the private EKS
  # endpoint name) do not resolve over the tunnel and everything looks connected but nothing works.
  dns_servers = coalesce(each.value.dns_servers, [cidrhost(local.vpc_cidr, 2)])

  authentication_options {
    type                           = "federated-authentication"
    saml_provider_arn              = each.value.saml_provider_arn
    self_service_saml_provider_arn = each.value.portal_saml_provider_arn
  }

  connection_log_options {
    enabled              = true
    cloudwatch_log_group = aws_cloudwatch_log_group.this[each.key].name
  }

  client_login_banner_options {
    enabled     = var.banner_text != null
    banner_text = var.banner_text
  }

  tags = { Name = "${var.name}-${each.key}" }
}

resource "aws_ec2_client_vpn_network_association" "this" {
  for_each = local.association_pairs

  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this[each.value.audience].id
  subnet_id              = each.value.subnet
}

# Route creation and deletion are slow, so the provider defaults cause spurious failures.
resource "aws_ec2_client_vpn_route" "this" {
  for_each = local.route_pairs

  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this[each.value.audience].id
  destination_cidr_block = each.value.cidr
  target_vpc_subnet_id   = each.value.subnet

  timeouts {
    create = "10m"
    delete = "10m"
  }

  depends_on = [aws_ec2_client_vpn_network_association.this]
}

resource "aws_ec2_client_vpn_authorization_rule" "this" {
  for_each = local.authorization_pairs

  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this[each.value.audience].id
  target_network_cidr    = each.value.cidr
  description            = "${each.value.audience} to ${each.value.cidr}"

  # With a group ID only that identity provider group may use the route; without one, any signed-in user.
  # The provider accepts exactly one of the two arguments, so the unused one is null.
  authorize_all_groups = var.audiences[each.value.audience].saml_group_id == null ? true : null
  access_group_id      = var.audiences[each.value.audience].saml_group_id

  timeouts {
    create = "10m"
    delete = "10m"
  }

  depends_on = [aws_ec2_client_vpn_network_association.this]
}
