# 11. Own module of plain resources, used by Git source

Status: accepted

## Decision

The module is written in this repository from plain `aws_*` resources. No community modules are used. It is used by Git source and a version tag.

## Why

There is little code, and everyone who reads it sees what is created. The Terraform Registry needs the module at the repository root, which does not fit this layout.

## Trade-off

No Registry search or version constraint. Users pin a Git tag instead.
