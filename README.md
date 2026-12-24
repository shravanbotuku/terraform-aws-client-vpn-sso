# terraform-aws-client-vpn-sso

A Terraform module for AWS Client VPN with SAML single sign-on and MFA. It creates one endpoint per audience, and
each endpoint has its own network reach, session length, tunnel mode and logs.

The worked example is running `kubectl` from a laptop against an EKS cluster whose API is private only.

![From a laptop to a private cluster: sign in with MFA, get a route to one network, reach the Kubernetes API](docs/images/vpn-path.png)

- Users sign in with your identity provider and MFA. No shared keys and no client certificates.
- Routes and authorization rules are built from one list of networks, so they can't drift apart.
- Targets allow the endpoint's security group, not an address range.
- Written from plain `aws_*` resources. No community modules.

## Tested result

Two audiences, tested on 2026-12-24 in a lab account from a Windows laptop. The developers user belongs to the
developers group and nothing else:

| | No VPN | Developers VPN | Platform VPN |
|---|---|---|---|
| Internal tools (ArgoCD, Grafana) | no answer | sign-in page | sign-in page |
| Private EKS API | no answer | **no answer** | nodes `Ready` |

- A developer who tries the platform VPN is refused at the sign-in.
- Both endpoints (16 resources) are built in 8 min 32 s and destroyed in 6 min 51 s.
- The connection logs survive a destroy. Every event was compared by its ID, and none was missing.

The outputs, and one gap the tests found, are in [docs/test-results.md](docs/test-results.md).

![Two groups, two VPNs, and what each one reaches](docs/images/vpn-audiences.png)

## Use the module

```hcl
module "client_vpn" {
  source = "github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=v0.1.0"

  name_prefix            = "client-vpn-dev"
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

All inputs, and a sample with two groups, are in the [module README](terraform/modules/client-vpn/README.md).

## What you need first

1. A VPC with private subnets, and the resource to reach (for example a private EKS cluster).
2. A server certificate in ACM. `scripts/issue-server-cert.sh` makes one, see
   [docs/server-certificate.md](docs/server-certificate.md).
3. A SAML app in your identity provider and an IAM SAML provider made from its metadata. The steps for IAM
   Identity Center are in [docs/identity-center.md](docs/identity-center.md).

## This repository's lab

The `terraform/` roots show a full setup, applied in this order. `bootstrap` is applied by hand, the others with the
`terraform-apply` workflow, which waits for approval of the plan:

| Root | What it does | Kept between uses |
|---|---|---|
| `bootstrap` | State bucket and CI roles, applied once by hand | yes |
| `identity` | IAM SAML providers and the connection log groups | yes |
| `vpn` | Endpoints, security groups, logs, and the rule that opens the EKS API | no, destroy it after use |

Day routine: apply `vpn`, run `scripts/get-client-config.sh`, import the file in the AWS VPN Client, connect,
work, destroy `vpn`, run `scripts/teardown-check.sh`. Details are in [terraform/vpn](terraform/vpn/README.md).

## Cost

Each endpoint costs about $0.105 an hour (one subnet association plus a public IP), and each connected person $0.05 an
hour more. The lab has two endpoints: about $0.21 an hour, or about $153 if left on for a month. See
[docs/architecture.md](docs/architecture.md#6-cost-us-east-1-list-prices-checked-2026-12-20).

## What CI checks

Every pull request must pass these. All actions are pinned to a commit.

| Check | What it looks for |
|---|---|
| `terraform` | formatting, valid code in every folder, and the module's offline tests |
| `tflint`, `yamllint`, `shellcheck` | mistakes in Terraform, YAML and scripts |
| `checkov` | insecure AWS settings. The skipped checks and their reasons are in [.checkov.yaml](.checkov.yaml) |
| `gitleaks` | secrets, in the whole Git history |
| `actionlint`, `zizmor` | mistakes and security problems in the workflows |

A build or a destroy makes a plan, waits for approval, and applies that same saved plan. There is one maintainer, so the
approval is a pause to read the plan and not a second person's review.

## Limits

- Network-level access, not per-app access.
- No device-health check.
- An audience is stopped by each target's security group. The endpoint itself can send its allowed ports to the whole
  network.
- One subnet per endpoint in the lab, so one Availability Zone.
- Creating the IdP app is a manual console step.
- The server certificate and IdP metadata are renewed by hand, with 30 days of warning from
  `scripts/check-expiry.sh`.
- Tested on Windows only.

If something doesn't work, start with [docs/troubleshooting.md](docs/troubleshooting.md).

## More

- [Architecture](docs/architecture.md)
- [Test results](docs/test-results.md)
- [Decisions and trade-offs](docs/decisions.md)
- [Security policy](SECURITY.md)

## License

MIT
