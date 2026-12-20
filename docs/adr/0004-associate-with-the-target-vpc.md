# 4. Associate with the target VPC directly

Status: accepted

## Decision

The endpoint is associated with subnets in the VPC that holds the target, not with a separate hub VPC connected by peering.

## Why

A private EKS API name only resolves inside its own VPC. With a hub VPC the tunnel connects but the name does not resolve. Associating directly also avoids peering routes.

## Trade-off

One VPC per endpoint. Reaching other VPCs needs extra `destinations`, such as a peered or Transit Gateway network.
