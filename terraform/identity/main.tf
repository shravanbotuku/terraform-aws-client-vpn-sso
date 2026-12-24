# Parts of the VPN that stay between lab days. They cost nothing.

locals {
  name_prefix = "${var.project}-${var.environment}"

  # One SAML app per audience for the VPN client, plus one for the
  # self-service portal where it is used.
  saml_apps = merge(
    { for audience in var.saml_audiences : "${audience}-client" => { audience = audience, app = "client" } },
    { for audience in var.saml_portal_audiences : "${audience}-portal" => { audience = audience, app = "portal" } },
  )
}

# The server certificate is imported by scripts/issue-server-cert.sh, not by
# Terraform, so its private key never ends up in the state. This lookup makes
# the plan fail early if it has not been imported yet.
data "aws_acm_certificate" "server" {
  domain   = "${local.name_prefix}-server"
  types    = ["IMPORTED"]
  statuses = ["ISSUED"]
  tags     = { Name = "${local.name_prefix}-server" }
}

# The metadata of each SAML app is stored in SSM, not in Git.
# See docs/idp/identity-center.md.
data "aws_ssm_parameter" "saml_metadata" {
  for_each = local.saml_apps

  name = "/${var.project}/saml/${each.value.audience}/${each.value.app}"
}

resource "aws_iam_saml_provider" "audience_app" {
  for_each = local.saml_apps

  name                   = "${local.name_prefix}-${each.key}"
  saml_metadata_document = data.aws_ssm_parameter.saml_metadata[each.key].value
}

# Connection logs live here, not in the vpn stack, so they are still there after the VPN is destroyed.
# The vpn root sends each endpoint's logs to these groups.
resource "aws_cloudwatch_log_group" "vpn" {
  for_each = var.saml_audiences

  name              = "/${var.project}/${var.environment}/${each.key}"
  retention_in_days = var.log_retention_days
}

# The stream is kept here for two reasons. Deleting a stream deletes its events, so a stream in the vpn root
# would lose the logs at every destroy. And AWS can deliver a last event after the destroy, which makes the
# stream again and lets the next vpn apply fail because it already exists.
resource "aws_cloudwatch_log_stream" "vpn_connections" {
  for_each = aws_cloudwatch_log_group.vpn

  name           = "connections"
  log_group_name = each.value.name
}
