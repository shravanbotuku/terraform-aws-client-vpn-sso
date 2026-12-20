# Server certificate: issue and renew

The Client VPN endpoint presents a server certificate. Clients trust it only through the CA in their `.ovpn` file.
`scripts/issue-server-cert.sh` makes a new CA for each issue, signs one server certificate with it, imports both into
ACM, and deletes the CA key. Nothing private is kept on the laptop or in Git.

## First issue

Run it once per environment, before the first apply of `terraform/identity`. It changes the AWS account: it imports
one ACM certificate (no charge for imported certificates).

```bash
export AWS_PROFILE=lab-admin
scripts/issue-server-cert.sh client-vpn-dev --dry-run   # makes the files only, imports nothing
scripts/issue-server-cert.sh client-vpn-dev
```

The certificate gets the tag `Name=client-vpn-dev-server`. Terraform finds it by that tag; its ARN is never written
anywhere, because it contains the account ID.

## Renew

`scripts/check-expiry.sh client-vpn-dev` prints `RENEW` when fewer than 30 days are left. Then:

1. Run `scripts/issue-server-cert.sh client-vpn-dev` again. It re-imports into the same ACM certificate, so the
   ARN does not change and Terraform has nothing to update.
2. Download the client configuration again (`scripts/get-client-config.sh`). It carries the new CA. A client with the
   old file fails to connect with a certificate error until it has the new one.

Validity is 397 days (`CERT_DAYS`), so renewal is a yearly task.

## Why not a public ACM certificate

The AWS VPN Client checks the server against the CA in the `.ovpn` file. With a public CA there, every certificate
that CA has issued to anyone would pass, so the endpoint could be impersonated by someone who can redirect its DNS
name. A CA that signs only this one certificate closes that gap and needs no domain or DNS change.
