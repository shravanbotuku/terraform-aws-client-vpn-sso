region                 = "us-east-1"
project                = "client-vpn"
environment            = "dev"
github_repository_name = "shravanbotuku/terraform-aws-client-vpn-sso"

# Add an audience here once its SAML metadata is in SSM.
saml_audiences        = ["platform", "developers"]
saml_portal_audiences = []

log_retention_days = 365
