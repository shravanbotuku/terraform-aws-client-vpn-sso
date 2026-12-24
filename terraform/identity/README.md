# identity

The parts of the VPN that are kept between lab days. They cost about $0, and recreating them each day would mean
repeating manual steps.

| What | Purpose |
|---|---|
| IAM SAML provider `client-vpn-<env>-<audience>-client` | One per audience. Built from the metadata of the audience's VPN client app, read from SSM at `/client-vpn/saml/<audience>/client`. |
| Log group `/<project>/<env>/<audience>` | Connection logs of the audience, with one stream, `connections`. Both are kept after the VPN is destroyed. The `vpn` root sends the endpoint logs here. |
| IAM SAML provider `client-vpn-<env>-<audience>-portal` | Optional, one per audience with a self-service portal. Metadata at `/client-vpn/saml/<audience>/portal`. |
| Server certificate (looked up) | Imported by `scripts/issue-server-cert.sh`, found by its tag `Name=client-vpn-<env>-server`. The plan fails until it exists. |

## Order

1. Issue the server certificate: [docs/runbooks/server-certificate.md](../../docs/runbooks/server-certificate.md).
2. Create the identity provider app for each audience and store its metadata in SSM:
   [docs/idp/identity-center.md](../../docs/idp/identity-center.md).
3. Add the audiences to `saml_audiences` (and `saml_portal_audiences`) and apply through the `terraform-apply`
   workflow, root `identity`.

The daily teardown destroys only `vpn`; this root stays. `scripts/check-expiry.sh` warns 30 days before the server
certificate or an identity provider signing certificate expires.
