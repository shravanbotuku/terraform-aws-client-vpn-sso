# terraform-aws-client-vpn-sso

A Terraform module for AWS Client VPN with SAML single sign-on and MFA. It creates one endpoint per audience, and
each endpoint has its own network reach, session length, tunnel mode and logs.

The worked example is running `kubectl` from a laptop against an EKS cluster whose API is private only.

- Users sign in with your identity provider and MFA. No shared keys and no client certificates.
- Routes and authorization rules are built from one list of networks, so they can't drift apart.
- Targets allow the endpoint's security group, not an address range.
- Written from plain `aws_*` resources. No community modules.

## Tested result

Measured on 2026-12-20 in a lab account, from a Windows laptop:

| What | Result |
|---|---|
| Apply (9 resources) | 8 min 24 s, of which the subnet association took 6 min 34 s |
| `kubectl get nodes` over the VPN | 2 nodes, `Ready` |
| Private EKS API name over the VPN | resolves to private `10.x` addresses |
| `kubectl get nodes` without the VPN | times out after 10.2 s |

Open items are listed in [docs/architecture.md](docs/architecture.md#7-results-measured-2026-12-20).

## Use the module

```hcl
module "client_vpn" {
  source = "github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=v0.1.0"

  name                   = "client-vpn-dev"
  vpc_id                 = "vpc-..."
  subnet_ids             = ["subnet-..."]
  server_certificate_arn = "arn:aws:acm:..."

  audiences = {
    platform = {
      client_cidr       = "10.100.0.0/22"
      saml_provider_arn = "arn:aws:iam::...:saml-provider/..."
    }
  }
}
```

All inputs are in the [module README](terraform/modules/client-vpn/README.md). Runnable examples:
[minimal](examples/minimal) and [multi-audience](examples/multi-audience).

## What you need first

1. A VPC with private subnets, and the resource to reach (for example a private EKS cluster).
2. A server certificate in ACM. `scripts/issue-server-cert.sh` makes one, see
   [docs/runbooks/server-certificate.md](docs/runbooks/server-certificate.md).
3. A SAML app in your identity provider and an IAM SAML provider made from its metadata. The steps for IAM
   Identity Center are in [docs/idp/identity-center.md](docs/idp/identity-center.md).

## This repository's lab

The `terraform/` roots show a full setup. They are applied from GitHub Actions in this order:

| Root | What it does | Kept between uses |
|---|---|---|
| `bootstrap` | State bucket and CI roles, applied once by hand | yes |
| `identity` | IAM SAML providers and the connection log groups | yes |
| `vpn` | Endpoints, security groups, logs, and the rule that opens the EKS API | no, destroy it after use |

Day routine: apply `vpn`, run `scripts/get-client-config.sh`, import the file in the AWS VPN Client, connect,
work, destroy `vpn`, run `scripts/teardown-check.sh`. Details are in [terraform/vpn](terraform/vpn/README.md).

## Cost

About $0.105 an hour while the VPN exists (one subnet association plus a public IP) and about $0.155 while
someone is connected. Left on for a month it would cost about $76. See
[docs/architecture.md](docs/architecture.md#6-cost-us-east-1-list-prices-checked-2026-12-20).

## Limits

- Network-level access, not per-app access.
- No device-health check.
- Creating the IdP app is a manual console step.
- The server certificate and IdP metadata are renewed by hand, with 30 days of warning from
  `scripts/check-expiry.sh`.
- Tested on Windows only.

If something doesn't work, start with [docs/troubleshooting.md](docs/troubleshooting.md).

## More

- [Architecture and results](docs/architecture.md)
- [Decisions (ADRs)](docs/adr)
- [Security policy](SECURITY.md)

## License

MIT
