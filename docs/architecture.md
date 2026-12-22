# Architecture

`terraform-aws-client-vpn-sso` gives people private access to AWS networks through AWS Client VPN. Users sign
in with SAML single sign-on and MFA, and each audience gets its own endpoint. The worked example is running
`kubectl` from a laptop against an EKS cluster whose API is private only.

Status: built and tested once in a lab account on 2026-12-20. The results are in section 7. Anything not yet
tested is marked as such.

## 1. Goals

- Reach private AWS resources, such as a private EKS API, from a laptop without a public endpoint.
- Sign in with an identity provider (IdP) and MFA. No shared keys and no client certificates.
- One endpoint per audience, each with its own tunnel mode, reach, session length and logs.
- A module others can use in their own account. The lab is one user of it.
- Pay only while the VPN exists.

Not in scope: per-app access (AWS Verified Access), device management (MDM), site-to-site VPN, Transit Gateway.

## 2. Layers of control

A request from a laptop to the Kubernetes API passes these checks:

| # | Check | Enforced by | In the lab |
|---|---|---|---|
| 1 | Who you are | IdP sign-in with MFA; the SAML app is assigned only to the audience's group | IAM Identity Center, group `Operations` |
| 2 | Where you can go | Endpoint routes and authorization rules; egress of the endpoint's security group | the VPC on 443 and 53 only |
| 3 | What you can reach | The target's security group allows the VPN security group | cluster security group allows 443 from the VPN group |
| 4 | What you can do | Kubernetes RBAC through EKS access entries | managed in the platform repository |

The VPN does not pass the user's identity to Kubernetes. `kubectl` uses AWS credentials from the same IdP, and the
cluster maps that role to Kubernetes permissions through access entries.

A client connect handler (a Lambda that can refuse a connection, for example an old client version) is planned
and not built yet.

## 3. Repository layout

```
terraform/
  modules/client-vpn/   the reusable module, with offline tests
  bootstrap/            state bucket and CI roles, applied once by hand
  identity/             SAML providers and connection log groups, kept between lab days
  vpn/                  the lab's endpoints, created and destroyed each day
examples/
  minimal/              one audience, one subnet
  multi-audience/       two audiences with different reach and groups
docs/                   this file, ADRs, IdP guide, runbooks, troubleshooting
scripts/                certificate, client config, expiry and teardown checks
```

Each root keeps its settings in `params/<env>/terraform.tfvars`, as in the platform repository. The module is
used by Git source, for example
`github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=v0.1.0`.

## 4. Module design

Everything comes from one map of audiences. Adding an audience or a network is a data change:

```hcl
audiences = {
  platform = {
    client_cidr       = "10.100.0.0/22"
    saml_provider_arn = "arn:aws:iam::...:saml-provider/..."
  }
}
```

The module README lists every field and its default.

### Routes and authorization rules

- Each audience has a list of networks: the VPC, any `destinations`, and `0.0.0.0/0` for a full tunnel.
- One authorization rule is made per network, and one route per network and subnet.
- The VPC itself gets no route. AWS adds it when a subnet is associated, and a second one fails with
  `InvalidClientVpnDuplicateRoute`.
- Routes and rules are slow to create and delete, so they have 10-minute timeouts.

### DNS

Clients get the VPC resolver (VPC base address + 2, `10.0.0.2` in the lab) as their DNS server. Without it the
tunnel connects but the private EKS API name does not resolve.

### Security groups

Each endpoint has its own security group, with egress only to its networks and ports. Traffic from VPN clients
reaches the VPC from the endpoint's network interface, so targets allow this security group, not the client CIDR.

The ports are set per audience with `egress` (default 443/tcp, 53/tcp and 53/udp). In the lab, `platform` also has
5432/tcp, so database administrators can reach PostgreSQL. A database allows the VPN by naming its security group
(`<name>-<audience>-vpn`, here `client-vpn-dev-platform-vpn`) in its own ingress rule. That makes an order:

- Apply the VPN before the stack that has the database rule, because the group must exist first.
- Destroy that stack before the VPN. While a rule still refers to the group, AWS refuses to delete it.

### Certificates and SAML

- `scripts/issue-server-cert.sh` makes a new CA, signs one server certificate with it, imports it into ACM and
  deletes the CA key. The client trusts only that CA, and `scripts/get-client-config.sh` also pins the server
  name. No private key reaches Git or the Terraform state.
- Each audience needs a SAML app in the IdP. Its metadata is stored in SSM, and `terraform/identity` makes an IAM
  SAML provider from it. Identity Center can only create these apps in the console:
  see [idp/identity-center.md](idp/identity-center.md).
- `scripts/check-expiry.sh` warns 30 days before the server certificate or an IdP signing certificate expires.

### Logging

Each endpoint writes connection logs to a CloudWatch log group, kept 365 days by default, with an optional KMS key.
By default the module creates the log group. In the lab the groups are created by `terraform/identity` and passed in
(`existing_log_group_names`), so the logs are still there after the VPN is destroyed.

## 5. The lab

| Setting | Value |
|---|---|
| Account, Region | one lab account, us-east-1 |
| VPC | `platform-dev` (10.0.0.0/16), from the platform repository |
| Associated subnet | `platform-dev-private-us-east-1a` |
| Audience | `platform`: 10.100.0.0/22, split tunnel, 8-hour sessions |
| IdP | IAM Identity Center, app `client-vpn-platform`, group `Operations` |
| Server certificate | `client-vpn-dev-server`, RSA 2048, valid 397 days |
| EKS access | one rule on the cluster security group: TCP 443 from the VPN security group |

Client CIDRs must not overlap the platform VPCs (10.0.0.0/16 to 10.2.0.0/16).

### Order of operations

1. The platform network and cluster are applied first, from the platform repository.
2. `terraform/vpn` is applied with the `terraform-apply` workflow.
3. `scripts/get-client-config.sh` downloads the `.ovpn` file. The endpoint address changes each time.
4. Work.
5. `terraform/vpn` is destroyed with the `terraform-destroy` workflow, **before** the platform. The endpoint's
   network interface sits in a platform subnet and would block the platform's destroy.
6. `scripts/teardown-check.sh` confirms nothing is left.

The certificate and `terraform/identity` stay between days.

### State and CI

- This repository has its own state bucket and plan and apply roles, made by `terraform/bootstrap`.
- Plans run on pull requests and are posted as a comment, with the account ID masked.
- Apply and destroy run from `main` by hand (`workflow_dispatch`).
- Role ARNs and bucket names are GitHub secrets.

## 6. Cost (us-east-1, list prices checked 2026-12-20)

| Item | Price |
|---|---|
| Subnet association | $0.10 per hour |
| Connection | $0.05 per hour while connected |
| Public IPv4 address | about $0.005 per hour |
| Logs, SSM standard parameter, imported certificate, SAML provider | about $0 at lab volume |

The lab costs about $0.105 an hour while the VPN exists and about $0.155 while connected. Left on for a month it
would be about $76, so it is destroyed after use.

## 7. Results (measured 2026-12-20)

| What | Result |
|---|---|
| `terraform/vpn` apply, start to finish | 8 min 24 s (9 resources) |
| of which the endpoint | 16 s |
| of which the subnet association | 6 min 34 s |
| Sign-in | browser opens Identity Center, then "Authentication successful" on `127.0.0.1:35001` |
| `kubectl get nodes` over the VPN | 2 nodes, `Ready` |
| Private EKS API name over the VPN | resolves to private `10.x` addresses |
| `kubectl get nodes --request-timeout=10s` without the VPN | times out after 10.2 s |
| `terraform/identity` apply | 1 resource (the SAML provider) |
| Connection log: sign-in handshake | one `assertion-received` attempt at 16:09:31, then a second attempt `successful` at 16:09:36 (UTC) |
| Connection log: session | 16:09:36 to 16:12:43, 3 min 7 s, about 47 KB in and 72 KB out |
| Connection log delivery | the log stream appeared at 16:29:58, about 17 minutes after the session ended |

Not yet measured: destroy time, cost of a lab day from Cost Explorer, a connection refused by a connect handler.

### Open findings

- **Connection logs arrive late.** Events were delivered about 17 minutes after the session ended. Do not
  rely on them for live monitoring. In the lab they are kept after destroy, because the log groups belong to
  `terraform/identity`.
- **Second audience not tested.** The module supports several audiences and its tests cover it, but a second
  endpoint has not been applied in the lab.

## 8. ADRs

See [adr/](adr/). Short summary:

1. Client VPN with SAML sign-in, over mutual TLS client certificates.
2. MFA at the IdP, not in AWS.
3. One endpoint per audience, over one shared endpoint.
4. Associate with the target VPC directly, over a hub VPC.
5. Split tunnel by default.
6. Authorization rules from the same network list as routes; no VPC route.
7. Targets allow the VPN security group, not the client CIDR.
8. SAML metadata in SSM, not in Git.
9. Server certificate from a one-time private CA.
10. A kept identity stack and a daily VPN stack.
11. Own module of plain resources, used by Git source.
12. Own state bucket and CI roles.

## 9. Limits

- Network-level access, not per-app access.
- No device check. A connect handler would only see what the client reports.
- The IdP app is created by hand in the console.
- The server certificate and IdP metadata are renewed by hand, with 30 days of warning.
- The lab uses one Availability Zone. For high availability, associate one subnet per zone.
- One account. A larger setup would run the VPN in a shared network account.
- Changing an audience's client CIDR replaces its endpoint.
- Tested on Windows only.
- Built to common security practice, not certified against any standard.
