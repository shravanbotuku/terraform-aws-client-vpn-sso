# Plans the module against a fake AWS provider: no account and no credentials needed.
mock_provider "aws" {
  mock_data "aws_vpc" {
    defaults = {
      cidr_block = "10.0.0.0/16"
    }
  }
}

variables {
  name                   = "test-vpn"
  vpc_id                 = "vpc-0123456789abcdef0"
  subnet_ids             = ["subnet-aaaa1111", "subnet-bbbb2222"]
  server_certificate_arn = "arn:aws:acm:us-east-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
}

run "one_audience_split_tunnel" {
  command = plan

  variables {
    audiences = {
      platform = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/test"
      }
    }
  }

  assert {
    condition     = length(aws_ec2_client_vpn_endpoint.this) == 1 && length(aws_ec2_client_vpn_network_association.this) == 2
    error_message = "One endpoint, associated with both subnets."
  }

  assert {
    condition     = length(aws_ec2_client_vpn_route.this) == 0
    error_message = "A VPC-only audience needs no routes: AWS adds the VPC route itself, and a second one fails."
  }

  assert {
    condition     = keys(aws_ec2_client_vpn_authorization_rule.this) == ["platform/10.0.0.0-16"]
    error_message = "The VPC CIDR needs an authorization rule even though it has no route."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.this["platform"].dns_servers == tolist(["10.0.0.2"])
    error_message = "DNS must default to the VPC resolver (VPC CIDR base + 2)."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.this["platform"].split_tunnel == true && aws_ec2_client_vpn_endpoint.this["platform"].session_timeout_hours == 8
    error_message = "Defaults: split tunnel, 8-hour sessions."
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.this) == 3
    error_message = "Default egress is 443/tcp, 53/tcp and 53/udp to the VPC."
  }
}

run "extra_destination_gets_route_per_subnet" {
  command = plan

  variables {
    audiences = {
      ops = {
        client_cidr       = "10.100.4.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/test"
        destinations      = ["10.0.0.0/16", "172.16.0.0/16"]
      }
    }
  }

  assert {
    condition     = length(aws_ec2_client_vpn_route.this) == 2
    error_message = "172.16.0.0/16 needs one route per subnet, and the VPC CIDR in the list must be ignored."
  }

  assert {
    condition     = length(aws_ec2_client_vpn_authorization_rule.this) == 2
    error_message = "One rule for the VPC CIDR and one for the extra network."
  }
}

run "full_tunnel_adds_default_route" {
  command = plan

  variables {
    audiences = {
      staff = {
        client_cidr       = "10.100.8.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/test"
        split_tunnel      = false
      }
    }
  }

  assert {
    condition     = length([for r in aws_ec2_client_vpn_route.this : r if r.destination_cidr_block == "0.0.0.0/0"]) == 2
    error_message = "A full tunnel routes 0.0.0.0/0 through every associated subnet."
  }
}

run "two_audiences_are_independent" {
  command = plan

  variables {
    audiences = {
      platform = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/a"
      }
      developers = {
        client_cidr       = "10.100.4.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/b"
        saml_group_id     = "group-1"
      }
    }
  }

  assert {
    condition     = length(aws_ec2_client_vpn_endpoint.this) == 2 && length(aws_security_group.this) == 2 && length(aws_cloudwatch_log_group.this) == 2
    error_message = "Each audience has its own endpoint, security group and log group."
  }

  assert {
    condition     = aws_ec2_client_vpn_authorization_rule.this["developers/10.0.0.0-16"].access_group_id == "group-1" && aws_ec2_client_vpn_authorization_rule.this["platform/10.0.0.0-16"].authorize_all_groups == true
    error_message = "A saml_group_id limits that audience only."
  }
}

run "rejects_overlapping_client_cidr" {
  command = plan

  variables {
    audiences = {
      a = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/a"
      }
      b = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/b"
      }
    }
  }

  expect_failures = [var.audiences]
}

run "rejects_bad_session_timeout" {
  command = plan

  variables {
    audiences = {
      a = {
        client_cidr           = "10.100.0.0/22"
        saml_provider_arn     = "arn:aws:iam::111111111111:saml-provider/a"
        session_timeout_hours = 7
      }
    }
  }

  expect_failures = [var.audiences]
}
