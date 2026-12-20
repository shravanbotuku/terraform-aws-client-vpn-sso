# 7. Targets allow the VPN security group

Status: accepted

## Decision

Resources such as the EKS cluster allow the endpoint's security group as a source, not the client address range.

## Why

Traffic from VPN clients enters the VPC from the endpoint's network interface, so the VPC sees that interface and its security group, not the client range.

## Trade-off

The rule is in the target's security group, so it must be created and removed with the VPN. In the lab it is part of `terraform/vpn`.
