# 2. MFA at the identity provider

Status: accepted

## Decision

MFA is enforced by the IdP when the user signs in. AWS Client VPN has no MFA setting of its own for SAML.

## Why

The IdP already knows the user's factors and policies. Enforcing MFA there means the VPN follows the same rules as every other sign-in.

## Trade-off

If the IdP is set up without MFA, the VPN has none either. The docs say to check this in the IdP.
