# 6. Routes and authorization rules come from one list

Status: accepted

## Decision

Each audience has one list of networks. Authorization rules are made from the list, and routes from the same list without the VPC's own range.

## Why

A route without a matching rule, or a rule without a route, fails in a way that is hard to see: the tunnel connects and traffic goes nowhere. AWS also adds the VPC route itself and rejects a second one.

## Trade-off

The VPC range is a special case in the code, and it is covered by tests.
