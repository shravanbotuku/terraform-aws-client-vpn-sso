# Architecture

`terraform-aws-client-vpn-sso` gives people private access to AWS networks through AWS Client VPN. Users sign
in with SAML single sign-on and MFA, and each audience gets its own endpoint. The worked example is running
`kubectl` from a laptop against an EKS cluster whose API is private only.

Status: built, tested and destroyed several times in a lab account, last on 2026-12-24 with two audiences. The outputs are in
[test-results.md](test-results.md), which also lists what was not tested.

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
| 1 | Who you are | IdP sign-in with MFA; the SAML app is assigned only to the audience's group | IAM Identity Center, one app and one group per audience |
| 2 | Where you can go | Endpoint routes and authorization rules; egress of the endpoint's security group | the VPC on 443 and 53, plus 5432 for `platform` |
| 3 | What you can reach | The target's security group allows the VPN security group | cluster security group allows 443 from the `platform` VPN group only |
| 4 | What you can do | Kubernetes RBAC through EKS access entries | managed in the platform repository |

The VPN does not pass the user's identity to Kubernetes. `kubectl` uses AWS credentials from the same IdP, and the
cluster maps that role to Kubernetes permissions through access entries.

Check 3 is what keeps `developers` out of the cluster. Their endpoint can still send its allowed ports to the whole VPC,
so every target needs its own rule. A shared load balancer needs care: a rule on it opens everything behind it.

![Two groups, two VPNs, and what each one reaches](images/vpn-audiences.png)

## 3. Repository layout

```
terraform/
  modules/client-vpn/   the reusable module, with offline tests
  bootstrap/            state bucket and CI roles, applied once by hand
  identity/             SAML providers and connection log groups, kept between lab days
  vpn/                  the lab's endpoints, created and destroyed each day
docs/                   this file, test results, decisions, sign-in setup, server certificate, troubleshooting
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

Clients get the VPC resolver (VPC base address + 2, `10.0.0.2` in the lab) as their DNS server, so names
in private hosted zones work. The name of a private EKS API resolves to private addresses in public DNS too, but some
home routers and DNS filters block such answers. With the VPC resolver this does not matter.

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
  see [identity-center.md](identity-center.md).
- `scripts/check-expiry.sh` warns 30 days before the server certificate or an IdP signing certificate expires.

### Logging

Each endpoint writes connection logs to a CloudWatch log group, kept 365 days by default, with an optional KMS key.
By default the module creates the log group and its stream. In the lab both are created by `terraform/identity` and
passed in (`existing_log_destinations`), so a destroy of the VPN leaves the logs alone. Keeping only the group is not
enough: deleting a stream deletes its events.

Two limits: events arrive late, about 17 to 30 minutes after a session ends, so the logs are a record and not an alarm. The
username is `N/A` until a sign-in succeeds, so a refused person is found in CloudTrail and not here. The events hold
usernames and public addresses, which is personal data.

## 5. The lab

| Setting | Value |
|---|---|
| Account, Region | one lab account, us-east-1 |
| VPC | `platform-dev` (10.0.0.0/16), from the platform repository |
| Associated subnet | `platform-dev-private-us-east-1a` |
| Audience `platform` | 10.100.0.0/22, app `client-vpn-platform`, group `Operations`, may reach the EKS API |
| Audience `developers` | 10.100.4.0/22, app `client-vpn-developers`, group `vpn-developers`, no rule into the EKS API |
| Both | IAM Identity Center, split tunnel, 8-hour sessions |
| Server certificate | `client-vpn-dev-server`, RSA 2048, valid 397 days |
| EKS access | one rule on the cluster security group: TCP 443 from the `platform` VPN security group |

Client CIDRs must not overlap the platform VPCs (10.0.0.0/16 to 10.2.0.0/16).

### Order of operations

1. The platform network and cluster are applied first, from the platform repository.
2. `terraform/vpn` is applied with the `terraform-apply` workflow.
3. `scripts/get-client-config.sh` downloads the `.ovpn` file. The endpoint address changes each time.
4. Work.
5. `terraform/vpn` is destroyed with the same workflow, action `destroy`, **before** the platform. The endpoint's
   network interface sits in a platform subnet and would block the platform's destroy.
6. `scripts/teardown-check.sh` confirms nothing is left.

The certificate and `terraform/identity` stay between days.

### State and CI

- This repository has its own state bucket and plan and apply roles, made by `terraform/bootstrap`.
- Three workflows: `ci` checks the code, `terraform-plan` posts plans on pull requests, and `terraform-apply` applies
  or destroys one root.
- The account ID is masked in logs and comments. While the platform is off there is no cluster to plan against, so the
  `vpn` plan says it was skipped.
- `terraform-apply` is started by hand on `main`. It makes a plan with the plan role, waits for approval, and applies
  that same saved plan with the apply role.
- Role ARNs and bucket names are GitHub secrets.

## 6. Cost (us-east-1, list prices checked 2026-12-20)

| Item | Price |
|---|---|
| Subnet association | $0.10 per hour |
| Connection | $0.05 per hour while connected |
| Public IPv4 address | about $0.005 per hour |
| Logs, SSM standard parameter, imported certificate, SAML provider | about $0 at lab volume |

Each endpoint costs about $0.105 an hour. The lab has two, so about $0.21 an hour, plus $0.05 for each connected person.
Left on for a month it would be about $153, so it is destroyed after use.

## 7. Results

The tests, their outputs and the measured times are in [test-results.md](test-results.md).

## 8. Decisions

The reasons behind the design, with the trade-off of each choice, are in [decisions.md](decisions.md).

## 9. Limits

- Network-level access, not per-app access.
- No device check. An infected laptop with a valid sign-in gets in.
- No alerts, and the logs are in the same account, so an administrator could delete them.
- The IdP app is created by hand in the console.
- The server certificate and IdP metadata are renewed by hand, with 30 days of warning.
- The lab uses one Availability Zone. For high availability, associate one subnet per zone.
- One account. A larger setup would run the VPN in a shared network account.
- Changing an audience's client CIDR replaces its endpoint.
- Tested on Windows only.
- Built to common security practice, not certified against any standard.
