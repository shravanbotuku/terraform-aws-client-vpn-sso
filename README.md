# terraform-aws-client-vpn-sso

> Work in progress. The design is written; the module is not built yet. Nothing below is a measured result.

A Terraform module for AWS Client VPN with SAML single sign-on and MFA. It creates one endpoint per audience, and
each endpoint has its own tunnel mode, network reach, session length and logs. The worked example is running
`kubectl` from a laptop against an EKS cluster whose API endpoint is private only.

- Sign in with your identity provider and MFA. No shared keys and no client certificates.
- Routes and authorization rules come from one list of destinations, so they cannot drift apart.
- Access to the target is granted to the endpoint's security group, not to an address range.
- Written from scratch as plain `aws_*` resources, with no community modules.
- Used by Git source: `github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=<tag>`.

See [docs/architecture.md](docs/architecture.md) for the design, the ADRs and the limits.

## License

MIT
