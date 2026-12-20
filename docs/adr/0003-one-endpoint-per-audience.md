# 3. One endpoint per audience

Status: accepted

## Decision

Each audience (for example platform engineers and developers) gets its own Client VPN endpoint, client range, security group and log group.

## Why

Reach, session length and tunnel mode differ by audience. Separate endpoints keep those settings apart and give each audience its own security group to allow in the target.

## Trade-off

Each endpoint with an association is billed per hour, so more audiences cost more. A user in two audiences needs two profiles.
