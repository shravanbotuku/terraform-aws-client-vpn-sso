# 8. SAML metadata in SSM Parameter Store

Status: accepted

## Decision

The IdP's SAML metadata is stored as an SSM parameter. Terraform reads it and makes the IAM SAML provider from it.

## Why

The metadata holds the IdP's signing certificate. It is not secret, but it is specific to one account and should not be in a public repository. SSM keeps it out of Git and out of the code.

## Trade-off

Uploading it is a manual step, and rotation is manual too (see the IdP metadata runbook).
