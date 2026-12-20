# The parts of the VPN that stay between days: the SAML providers, and a check that the server
# certificate exists. Both cost about $0, and recreating them each day would mean repeating manual
# steps (creating identity provider apps and uploading their metadata).
#
# The server certificate itself is not created here. scripts/issue-server-cert.sh makes it from a
# one-time private CA and imports it into ACM, so no private key ever reaches the Terraform state.

locals {
  name = "${var.project}-${var.environment}"
}

# --- Server certificate (looked up, not created) --------------------------------------------------
# Fails the plan with a clear message if the certificate has not been imported yet.
data "aws_acm_certificate" "server" {
  domain   = "${local.name}-server"
  types    = ["IMPORTED"]
  statuses = ["ISSUED"]
  tags     = { Name = "${local.name}-server" }
}

# --- SAML providers -------------------------------------------------------------------------------
# One IAM SAML provider per identity provider app, built from that app's metadata.
# The metadata is read from SSM Parameter Store, so it is never kept in Git:
#   /<project>/saml/<audience>/client   app used by the VPN client to sign in
#   /<project>/saml/<audience>/portal   app used by the self-service portal (optional)
locals {
  saml_apps = merge(
    { for a in var.saml_audiences : "${a}-client" => { audience = a, kind = "client" } },
    { for a in var.saml_portal_audiences : "${a}-portal" => { audience = a, kind = "portal" } },
  )
}

data "aws_ssm_parameter" "saml_metadata" {
  for_each = local.saml_apps

  name = "/${var.project}/saml/${each.value.audience}/${each.value.kind}"
}

resource "aws_iam_saml_provider" "this" {
  for_each = local.saml_apps

  name                   = "${local.name}-${each.key}"
  saml_metadata_document = data.aws_ssm_parameter.saml_metadata[each.key].value
}
