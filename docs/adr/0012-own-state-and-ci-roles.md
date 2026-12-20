# 12. Own state bucket and CI roles

Status: accepted

## Decision

This repository has its own state bucket and plan and apply roles, made by `terraform/bootstrap`. The account's existing GitHub OIDC provider is reused.

## Why

The VPN and the platform have different lifecycles and different people may work on them. Separate state and roles stop one from changing the other. An account can have only one provider for GitHub, so it is looked up.

## Trade-off

The bootstrap root is applied once by hand, with state kept locally. It must not be lost.
