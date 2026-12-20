# 9. Server certificate from a one-time private CA

Status: accepted

## Decision

`scripts/issue-server-cert.sh` creates a new CA, signs one server certificate, imports it into ACM and deletes the CA key. The client config also pins the server name.

## Why

The client trusts whatever CA is in its config. With a public CA, every certificate that CA issued would be accepted. A CA that signed only one certificate can't be used to impersonate the server. No private key goes into Terraform state.

## Trade-off

Renewal is a script run each year, not automatic. `scripts/check-expiry.sh` gives 30 days of warning. AWS Private CA was not used because it has a monthly fee per CA, which is not worth it for one certificate.
