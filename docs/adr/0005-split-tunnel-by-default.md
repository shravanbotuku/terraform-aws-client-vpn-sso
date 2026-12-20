# 5. Split tunnel by default

Status: accepted

## Decision

Only traffic for the VPN's networks goes through the tunnel. A full tunnel is an option per audience (`split_tunnel = false`).

## Why

Sending all traffic through the VPN is more cost and more load, and it breaks other sign-ins and video calls on the user's laptop.

## Trade-off

Internet traffic is not inspected or filtered by the VPN. If that is required, use a full tunnel and filter in the VPC.
