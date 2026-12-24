region                 = "us-east-1"
project                = "client-vpn"
environment            = "dev"
github_repository_name = "shravanbotuku/terraform-aws-client-vpn-sso"

platform_name = "platform-dev"

# One subnet keeps the lab cheap. Each association costs $0.10 an hour.
subnet_names = ["platform-dev-private-us-east-1a"]

# Must not overlap the platform VPCs (10.0.0.0/16 to 10.2.0.0/16).
audiences = {
  platform = {
    client_cidr    = "10.100.0.0/22"
    eks_api_access = true

    # Cluster API and DNS, plus PostgreSQL for the database administrators.
    egress = [
      { protocol = "tcp", from_port = 443, to_port = 443 },
      { protocol = "tcp", from_port = 53, to_port = 53 },
      { protocol = "udp", from_port = 53, to_port = 53 },
      { protocol = "tcp", from_port = 5432, to_port = 5432 },
    ]
  }

  # Can sign in and use the VPC's DNS, but no rule lets it into the cluster API.
  developers = {
    client_cidr = "10.100.4.0/22"
  }
}
