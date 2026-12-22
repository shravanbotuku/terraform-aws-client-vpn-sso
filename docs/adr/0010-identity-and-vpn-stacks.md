# 10. A kept identity stack and a daily VPN stack

Status: accepted

## Decision

`terraform/identity` (SAML providers) stays in the account. `terraform/vpn` is created and destroyed as needed.

## Why

The VPN bills by the hour, but the identity parts cost nothing and need manual steps. Keeping them avoids repeating those steps.

## Trade-off

Two roots to apply, in order: identity first, then vpn.
