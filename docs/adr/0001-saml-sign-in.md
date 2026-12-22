# 1. Client VPN with SAML sign-in

Status: accepted

## Decision

Users sign in to the VPN with SAML through the identity provider (IdP). The endpoints use federated authentication, not mutual TLS client certificates.

## Why

MFA and account removal are handled in one place, the IdP. There are no client certificates to hand out, rotate or lose, and no shared keys.

## Trade-off

The AWS VPN Client is required, because other OpenVPN clients cannot do the SAML browser sign-in. Creating the IdP app is a manual step.
