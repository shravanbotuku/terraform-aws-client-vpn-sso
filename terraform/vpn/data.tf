locals {
  name_prefix = "${var.project}-${var.environment}"
}

data "aws_caller_identity" "current" {}

data "aws_vpc" "platform" {
  tags = { Name = var.platform_name }
}

data "aws_subnet" "vpn" {
  for_each = toset(var.subnet_names)

  vpc_id = data.aws_vpc.platform.id
  tags   = { Name = each.value }
}

data "aws_eks_cluster" "platform" {
  name = var.platform_name
}

# Imported by scripts/issue-server-cert.sh.
data "aws_acm_certificate" "server" {
  domain   = "${local.name_prefix}-server"
  types    = ["IMPORTED"]
  statuses = ["ISSUED"]
  tags     = { Name = "${local.name_prefix}-server" }
}

# Created by terraform/identity.
data "aws_iam_saml_provider" "client" {
  for_each = var.audiences

  arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:saml-provider/${local.name_prefix}-${each.key}-client"
}

data "aws_iam_saml_provider" "portal" {
  for_each = { for name, audience in var.audiences : name => audience if audience.portal }

  arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:saml-provider/${local.name_prefix}-${each.key}-portal"
}

# Created by terraform/identity, so the logs outlive this stack. The stream in it is
# made there too, always with the name "connections".
data "aws_cloudwatch_log_group" "vpn" {
  for_each = var.audiences

  name = "/${var.project}/${var.environment}/${each.key}"
}
