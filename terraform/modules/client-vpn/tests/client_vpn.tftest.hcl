# These tests use a mock AWS provider, so they run without an AWS account.

mock_provider "aws" {
  mock_data "aws_vpc" {
    defaults = {
      cidr_block = "10.0.0.0/16"
    }
  }
}

variables {
  name_prefix            = "test"
  vpc_id                 = "vpc-0123456789abcdef0"
  subnet_ids             = ["subnet-a", "subnet-b"]
  server_certificate_arn = "arn:aws:acm:us-east-1:111111111111:certificate/test"
}

run "defaults" {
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
    condition     = length(aws_ec2_client_vpn_network_association.audience_subnet) == 2
    error_message = "The endpoint should be associated with both subnets."
  }

  assert {
    condition     = length(aws_ec2_client_vpn_route.audience_network) == 0
    error_message = "No routes expected: AWS adds the VPC route itself."
  }

  assert {
    condition     = keys(aws_ec2_client_vpn_authorization_rule.audience_network) == ["platform:10.0.0.0/16"]
    error_message = "The VPC should still have an authorization rule."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.audience["platform"].dns_servers == tolist(["10.0.0.2"])
    error_message = "DNS should default to the VPC resolver."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.audience["platform"].split_tunnel && aws_ec2_client_vpn_endpoint.audience["platform"].session_timeout_hours == 8
    error_message = "Defaults should be split tunnel and 8-hour sessions."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.audience["platform"].disconnect_on_session_timeout
    error_message = "A session should end when it reaches the limit."
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.vpn_endpoint) == 3
    error_message = "Default egress should be 443/tcp, 53/tcp and 53/udp to the VPC."
  }
}

run "extra_destination" {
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
    condition     = length(aws_ec2_client_vpn_route.audience_network) == 2
    error_message = "172.16.0.0/16 needs a route per subnet, and the VPC should be skipped."
  }

  assert {
    condition     = length(aws_ec2_client_vpn_authorization_rule.audience_network) == 2
    error_message = "Expected one rule for the VPC and one for 172.16.0.0/16."
  }
}

run "full_tunnel" {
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
    condition     = length([for r in aws_ec2_client_vpn_route.audience_network : r if r.destination_cidr_block == "0.0.0.0/0"]) == 2
    error_message = "A full tunnel needs a 0.0.0.0/0 route per subnet."
  }
}

run "two_audiences" {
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
    condition     = length(aws_ec2_client_vpn_endpoint.audience) == 2 && length(aws_security_group.vpn_endpoint) == 2
    error_message = "Each audience should get its own endpoint and security group."
  }

  assert {
    condition     = aws_ec2_client_vpn_authorization_rule.audience_network["developers:10.0.0.0/16"].access_group_id == "group-1"
    error_message = "developers should be limited to its group."
  }

  assert {
    condition     = aws_ec2_client_vpn_authorization_rule.audience_network["platform:10.0.0.0/16"].authorize_all_groups
    error_message = "platform has no group, so every signed-in user should be allowed."
  }
}

run "same_client_cidr_twice" {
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

run "bad_session_timeout" {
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

run "client_cidr_too_small" {
  command = plan

  variables {
    audiences = {
      a = {
        client_cidr       = "10.100.0.0/24"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/a"
      }
    }
  }

  expect_failures = [var.audiences]
}

run "existing_log_destination" {
  command = plan

  variables {
    existing_log_destinations = { platform = { group = "/existing/platform", stream = "kept" } }
    audiences = {
      platform = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/a"
      }
      developers = {
        client_cidr       = "10.100.4.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/b"
      }
    }
  }

  assert {
    condition     = keys(aws_cloudwatch_log_group.connections) == ["developers"]
    error_message = "A log group should be created only for the audience without an existing one."
  }

  # A stream made here would be deleted with the VPN, and its events with it.
  assert {
    condition     = keys(aws_cloudwatch_log_stream.connections) == ["developers"]
    error_message = "A log stream should be created only for the audience without an existing one."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.audience["platform"].connection_log_options[0].cloudwatch_log_group == "/existing/platform"
    error_message = "The endpoint should log to the existing group."
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.audience["platform"].connection_log_options[0].cloudwatch_log_stream == "kept"
    error_message = "The endpoint should log to the existing stream."
  }
}

run "log_stream_per_audience" {
  command = plan

  variables {
    audiences = {
      platform = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/a"
      }
    }
  }

  assert {
    condition     = aws_ec2_client_vpn_endpoint.audience["platform"].connection_log_options[0].cloudwatch_log_stream == "connections"
    error_message = "The endpoint should use the log stream the module creates."
  }
}

run "extra_egress_port" {
  command = plan

  variables {
    audiences = {
      platform = {
        client_cidr       = "10.100.0.0/22"
        saml_provider_arn = "arn:aws:iam::111111111111:saml-provider/a"
        egress = [
          { protocol = "tcp", from_port = 443, to_port = 443 },
          { protocol = "tcp", from_port = 5432, to_port = 5432 },
        ]
      }
    }
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.vpn_endpoint) == 2
    error_message = "Each listed port should get one egress rule."
  }
}
