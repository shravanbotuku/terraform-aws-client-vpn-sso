# Two roles per environment, used by the plan and apply workflows of the identity and vpn roots.
# The permissions are an exact list, taken from the calls that earlier runs made (CloudTrail) and
# from the AWS service authorization reference. A new kind of resource needs its actions added here.

locals {
  account_id = data.aws_caller_identity.current.account_id
  ec2_arn    = "arn:aws:ec2:${var.region}:${local.account_id}"
  logs_arn   = "arn:aws:logs:${var.region}:${local.account_id}:log-group:/${var.project}/${var.environment}/*"
  saml_arn   = "arn:aws:iam::${local.account_id}:saml-provider/${local.name_prefix}-*"

  # State of the two roots that CI runs. The bootstrap state is left out: only a person touches it.
  ci_state_arns = [for root in ["identity", "vpn"] : "${aws_s3_bucket.state.arn}/${var.environment}/${root}.tfstate"]
  ci_lock_arns  = [for state_arn in local.ci_state_arns : "${state_arn}.tflock"]

  # Plans that wait for approval. The plan role writes them and the apply role reads them.
  ci_plans_arn = "${aws_s3_bucket.state.arn}/plans/${var.environment}/*"
}

# --- What both roles may read ---

data "aws_iam_policy_document" "terraform_read" {
  # Lookups that AWS offers for the whole account only, or that Terraform makes by filter.
  statement {
    sid = "LookUpNetworkAndVpn"
    actions = [
      "ec2:DescribeClientVpnAuthorizationRules",
      "ec2:DescribeClientVpnEndpoints",
      "ec2:DescribeClientVpnTargetNetworks",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DescribeRouteTables",
      "ec2:DescribeSecurityGroupRules",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSubnets",
      "ec2:DescribeVpcAttribute",
      "ec2:DescribeVpcs",
      "acm:ListCertificates",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }

  # The public part of the server certificate. The private key cannot be read with these.
  statement {
    sid       = "ReadServerCertificate"
    actions   = ["acm:DescribeCertificate", "acm:GetCertificate", "acm:ListTagsForCertificate"]
    resources = ["arn:aws:acm:${var.region}:${local.account_id}:certificate/*"]
  }

  statement {
    sid       = "ReadLogGroups"
    actions   = ["logs:DescribeLogStreams", "logs:ListTagsForResource"]
    resources = [local.logs_arn]
  }

  statement {
    sid       = "ReadSamlProviders"
    actions   = ["iam:GetSAMLProvider"]
    resources = [local.saml_arn]
  }

  # SAML metadata of each identity provider app. Never kept in Git.
  statement {
    sid       = "ReadSamlMetadata"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.region}:${local.account_id}:parameter/${var.project}/saml/*"]
  }

  statement {
    sid       = "ReadPlatformCluster"
    actions   = ["eks:DescribeCluster"]
    resources = ["arn:aws:eks:${var.region}:${local.account_id}:cluster/${var.platform_name}"]
  }

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "ReadState"
    actions   = ["s3:GetObject"]
    resources = local.ci_state_arns
  }
}

# --- Plan role: changes nothing in the account, for pull requests and for the plan before an apply ---

data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only pull requests in this repository, and runs on main. Pull requests from forks get no token.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_repository}:pull_request",
        "repo:${var.github_repository}:ref:refs/heads/main",
      ]
    }

    # The ref of a pull request run is always refs/pull/<number>/merge. No branch other than main can log in.
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:ref"
      values   = ["refs/pull/*/merge", "refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "plan" {
  name                 = "${local.name_prefix}-github-plan"
  assume_role_policy   = data.aws_iam_policy_document.plan_trust.json
  max_session_duration = 3600
}

# Not the AWS managed ReadOnlyAccess policy: that one can read the data of every service in the account.
data "aws_iam_policy_document" "plan" {
  source_policy_documents = [data.aws_iam_policy_document.terraform_read.json]

  # The only thing it can write is a saved plan, and it can't read one back. Plans run without a state lock.
  statement {
    sid       = "SavePlan"
    actions   = ["s3:PutObject"]
    resources = [local.ci_plans_arn]
  }
}

resource "aws_iam_role_policy" "plan" {
  name   = "vpn-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan.json
}

# --- Apply role: changes the account, only from main through the apply workflow ---

data "aws_iam_policy_document" "apply_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only jobs in the GitHub environment named after this environment.
    # That environment allows only the main branch, and a job in it waits until a reviewer approves.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:environment:${var.environment}"]
    }

    # The GitHub environment allows only main. AWS checks it too, so a changed GitHub setting is not enough.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:ref"
      values   = ["refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "apply" {
  name                 = "${local.name_prefix}-github-apply"
  assume_role_policy   = data.aws_iam_policy_document.apply_trust.json
  max_session_duration = 7200 # creating or deleting a Client VPN route or association can take many minutes
}

# What the apply role may change, on top of what it may read.
# - It works only on VPN endpoints and security groups that carry this project's tags.
# - It has no rights on IAM roles, so it cannot change its own policies or trust.
# - It cannot delete logs or SAML providers. Those outlive the VPN, and a person removes them.
data "aws_iam_policy_document" "apply" {
  source_policy_documents = [data.aws_iam_policy_document.terraform_read.json]

  # A new endpoint or group must get this project's tags, so the rules below apply to it.
  statement {
    sid       = "CreateTaggedVpnResources"
    actions   = ["ec2:CreateClientVpnEndpoint", "ec2:CreateSecurityGroup"]
    resources = ["${local.ec2_arn}:client-vpn-endpoint/*", "${local.ec2_arn}:security-group/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Project"
      values   = [var.project]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Environment"
      values   = [var.environment]
    }
  }

  # Creating or changing an endpoint also needs the right to use its security group.
  statement {
    sid = "ManageOwnVpnResources"
    actions = [
      "ec2:CreateClientVpnEndpoint",
      "ec2:ModifyClientVpnEndpoint",
      "ec2:DeleteClientVpnEndpoint",
      "ec2:AssociateClientVpnTargetNetwork",
      "ec2:DisassociateClientVpnTargetNetwork",
      "ec2:AuthorizeClientVpnIngress",
      "ec2:RevokeClientVpnIngress",
      "ec2:DeleteSecurityGroup",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:ModifySecurityGroupRules",
    ]
    resources = ["${local.ec2_arn}:client-vpn-endpoint/*", "${local.ec2_arn}:security-group/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = [var.project]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Environment"
      values   = [var.environment]
    }
  }

  # A rule is a resource of its own. The group it belongs to must still be allowed, above or below.
  statement {
    sid       = "UseSecurityGroupRules"
    actions   = ["ec2:AuthorizeSecurityGroupEgress", "ec2:AuthorizeSecurityGroupIngress", "ec2:ModifySecurityGroupRules"]
    resources = ["${local.ec2_arn}:security-group-rule/*"]
  }

  statement {
    sid       = "UsePlatformVpc"
    actions   = ["ec2:CreateClientVpnEndpoint", "ec2:ModifyClientVpnEndpoint", "ec2:CreateSecurityGroup"]
    resources = ["${local.ec2_arn}:vpc/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Name"
      values   = [var.platform_name]
    }
  }

  statement {
    sid       = "UsePlatformPrivateSubnets"
    actions   = ["ec2:AssociateClientVpnTargetNetwork"]
    resources = ["${local.ec2_arn}:subnet/*"]

    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/Name"
      values   = ["${var.platform_name}-private-*"]
    }
  }

  # The rule that lets the VPN reach the private EKS API. EKS puts this tag on the cluster's security group.
  statement {
    sid       = "OpenEksApiToVpn"
    actions   = ["ec2:AuthorizeSecurityGroupIngress", "ec2:RevokeSecurityGroupIngress"]
    resources = ["${local.ec2_arn}:security-group/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/kubernetes.io/cluster/${var.platform_name}"
      values   = ["owned"]
    }
  }

  # Tags can be set only while creating something, so an existing resource cannot be tagged as ours.
  statement {
    sid     = "TagOnCreate"
    actions = ["ec2:CreateTags"]
    resources = [
      "${local.ec2_arn}:client-vpn-endpoint/*",
      "${local.ec2_arn}:security-group/*",
      "${local.ec2_arn}:security-group-rule/*",
    ]

    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values = [
        "CreateClientVpnEndpoint",
        "CreateSecurityGroup",
        "AuthorizeSecurityGroupEgress",
        "AuthorizeSecurityGroupIngress",
      ]
    }
  }

  statement {
    sid       = "CreateLogGroups"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutRetentionPolicy", "logs:TagResource"]
    resources = [local.logs_arn]
  }

  statement {
    sid       = "SetUpSamlProviders"
    actions   = ["iam:CreateSAMLProvider", "iam:UpdateSAMLProvider", "iam:TagSAMLProvider"]
    resources = [local.saml_arn]
  }

  # AWS makes this role itself, the first time an account creates a Client VPN endpoint.
  statement {
    sid       = "ClientVpnServiceLinkedRole"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/aws-service-role/clientvpn.amazonaws.com/*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["clientvpn.amazonaws.com"]
    }
  }

  statement {
    sid       = "ReadSavedPlan"
    actions   = ["s3:GetObject"]
    resources = [local.ci_plans_arn]
  }

  statement {
    sid       = "WriteState"
    actions   = ["s3:PutObject"]
    resources = local.ci_state_arns
  }

  # The lock is a small .tflock file next to the state.
  statement {
    sid       = "LockState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = local.ci_lock_arns
  }
}

resource "aws_iam_role_policy" "apply" {
  name   = "vpn-apply"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply.json
}
