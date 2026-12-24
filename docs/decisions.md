# Decisions

Why the VPN is built this way, and what each choice costs.

## Sign-in

### 1. SAML sign-in, not client certificates

Users sign in through the identity provider (IdP). MFA and account removal are then handled in one place, and there
are no client certificates to hand out, rotate or lose.

**Trade-off:** users need the AWS VPN Client, because other OpenVPN clients can't do the SAML browser sign-in. The
IdP app is created by hand.

### 2. MFA at the identity provider

Client VPN has no MFA setting of its own for SAML. The IdP enforces it, so the VPN follows the same rules as every
other sign-in.

**Trade-off:** if the IdP has no MFA, the VPN has none either. Check this in the IdP.

### 3. SAML metadata in SSM Parameter Store

Terraform reads the IdP's metadata from SSM and makes the IAM SAML provider from it. The metadata isn't secret, but
it belongs to one account and should not be in a public repository.

**Trade-off:** uploading and rotating it are manual steps, described in [identity-center.md](identity-center.md).

### 4. Server certificate from a one-time private CA

The client trusts whatever CA is in its config. With a public CA, any certificate from that CA would be accepted. Here
a new CA signs one certificate and its key is then deleted, so it can't be used to impersonate the server. No private
key goes into the Terraform state.

**Trade-off:** renewal is a script run once a year. AWS Private CA has a monthly fee per CA, which is not worth it for
one certificate.

## Network

### 5. One endpoint per audience

Reach, session length and tunnel mode differ by audience. Each audience gets its own endpoint, client range, security
group and log group, so the target can allow one audience and not another.

**Trade-off:** each endpoint is billed per hour, and a user in two audiences needs two profiles.

### 6. Associate with the target VPC, not a hub VPC

Clients reach the target directly, and the VPC's own resolver answers its private names. A hub VPC would add peering,
routes and DNS sharing between VPCs, which is not worth it for one VPC.

**Trade-off:** one VPC per endpoint. Reaching other networks needs extra `destinations`.

### 7. Split tunnel by default

Only traffic for the VPN's networks goes through the tunnel. Sending everything through it costs more, and gets in
the way of video calls and other sign-ins.

**Trade-off:** the VPN does not inspect internet traffic. If that is required, set `split_tunnel = false` for the
audience and filter in the VPC.

### 8. Routes and authorization rules from one list

A route without a rule, or a rule without a route, is hard to spot: the tunnel connects and traffic goes nowhere. Both
are made from the same list of networks, so they can't drift apart.

**Trade-off:** AWS adds the VPC's own route and rejects a second one, so the code treats the VPC range as a special
case. Tests cover it.

### 9. Targets allow the VPN security group

Client traffic enters the VPC from the endpoint's network interface, so the VPC sees that interface's security group
and not the client address range.

**Trade-off:** the rule sits in the target's security group, so it must be created and removed with the VPN.

## Terraform and CI

### 10. A kept `identity` root and a daily `vpn` root

The VPN bills by the hour. The sign-in setup and the logs cost almost nothing and must outlive it, so they are in a
root that stays.

**Trade-off:** two roots to apply in order, `identity` first.

### 11. Own module of plain resources, used by Git source

There is little code, and a reader sees exactly what is created. The Terraform Registry needs the module at the root of
the repository, which does not fit this layout.

**Trade-off:** no Registry search or version ranges. Users pin a Git tag.

### 12. Own state bucket and CI roles

The VPN and the platform have different lifecycles. Separate state and roles stop one from changing the other. The
account's GitHub OIDC provider is reused, because an account can have only one.

**Trade-off:** `bootstrap` is applied by hand. Its first apply uses a local state file, which is then moved to the
bucket.

### 13. Approve a saved plan, then apply that same plan

The apply workflow makes a plan, waits for approval, and applies exactly the plan that was approved. The plan job uses
a role that can't change AWS resources. The plan waits in the private state bucket, because anyone can download the
artifacts of a public repository. A checksum passed between the jobs shows if the file was replaced.

**Trade-off:** one more click per run. This project has one maintainer, who approves their own runs, so it is a pause to
read the plan and not a second person's review.
