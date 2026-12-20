# Identity for dev: the SAML providers, plus a check that the server certificate was imported.
# Applied in this project. Safe to commit: no account IDs or secrets.
region                 = "us-east-1"
project                = "client-vpn"
environment            = "dev"
github_repository_name = "shravanbotuku/terraform-aws-client-vpn-sso"

# Audiences whose identity provider app exists and whose metadata is in SSM (docs/idp/identity-center.md).
saml_audiences        = []
saml_portal_audiences = []
