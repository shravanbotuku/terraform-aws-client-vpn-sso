# Bootstrap for dev: the lab account. Safe to commit: no account IDs or secrets.
region      = "us-east-1"
project     = "client-vpn"
environment = "dev"

platform_name = "platform-dev" # same value as in terraform/vpn/params/dev

noncurrent_version_days = 90 # three months of old state versions for rollback

# As GitHub writes it in the token subject: owner@owner-id/repo@repo-id (the IDs are public).
github_repository           = "shravanbotuku@358654615/terraform-aws-client-vpn-sso@1504375984"
github_repository_name      = "shravanbotuku/terraform-aws-client-vpn-sso"
create_github_oidc_provider = false # the lab account already has one (an account can have only one)
