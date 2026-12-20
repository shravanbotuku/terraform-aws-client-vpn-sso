# Architecture

`terraform-aws-client-vpn-sso` is a Terraform module that gives people private access to AWS networks
through AWS Client VPN. Users sign in with SAML single sign-on and MFA, and each audience gets its own endpoint.
The worked example is `kubectl` against an EKS cluster whose API endpoint is private only.

Status: design agreed, not built. Every number in this repository comes from a real run in the lab account and
is marked with the date it was measured.

## 1. Goals

- Reach private AWS resources (first of all a private EKS API) from a laptop, with no public endpoint.
- Sign in with an identity provider (IdP) and MFA. No shared keys and no long-lived client certificates.
- One endpoint per audience. Each has its own tunnel mode, network reach, session length and logs.
- A reusable, documented module that anyone can drop into their own account. The lab is just one user of it.
- Low cost: pay only while the VPN exists, and tear it down every day.

Non-goals: per-app access (AWS Verified Access), device management (MDM), site-to-site VPN, Transit Gateway.

## 2. Layers of control

A request from a laptop to the Kubernetes API passes four checks, and each is enforced on its own:

| # | Check | Enforced by | Example (lab) |
|---|---|---|---|
| 1 | Who you are | IdP sign-in with MFA; SAML app assigned only to the audience's group | IAM Identity Center |
| 2 | Is this client allowed now | Client connect handler (Lambda), runs on every connect | minimum client version, allowed OS |
| 3 | Where you can go | Endpoint routes and authorization rules; endpoint security group egress | `platform` reaches the VPC on 443 and 53 only |
| 4 | What you can do there | Target security group, then Kubernetes RBAC through EKS access entries | cluster SG allows 443 only from the `platform` VPN SG |

The VPN does not pass the user's identity to Kubernetes. `kubectl` signs in with AWS credentials from the
same IdP (an Identity Center permission set), and the cluster maps that role to Kubernetes permissions
through access entries. The same group therefore controls both the VPN and Kubernetes access.

## 3. Repository layout

```
terraform/
  modules/client-vpn/   the reusable module
    main.tf             one Client VPN endpoint per audience
    network.tf          subnet associations, routes, authorization rules
    security_groups.tf  one security group per endpoint, egress limited to its destinations
    logging.tf          one CloudWatch log group per endpoint
    connect_handler.tf  optional client connect handler (Lambda)
    variables.tf, outputs.tf, versions.tf
    lambda/             handler source (Python)
    tests/              terraform test with mocked providers (no AWS account needed)
  bootstrap/            state bucket, CI roles (applied once, by hand)
  identity/             ACM server certificate, IAM SAML providers (kept between days, about $0)
  vpn/                  calls the module for the lab (created and destroyed each day)
    params/{dev,...}/terraform.tfvars   one file per environment, as in the platform repo
examples/               for people who use the module
  minimal/              one endpoint, one subnet, split tunnel
  multi-audience/       platform and developers endpoints with different reach
  private-eks/          access to a private EKS API (security group rule, DNS)
docs/                   architecture, ADRs, runbooks, IdP setup guides, troubleshooting
scripts/                preflight, validate-all, get-client-config, teardown-check
```

The folder layout follows `eks-platform-infra`: one root per layer under `terraform/`, parameters in
`params/<env>/`, modules in `terraform/modules/`. Others use the module by Git source, for example
`github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=v1.0.0`.
The module is plain `aws_*` resources written in this repository. No community modules are used.

## 4. Module design

### Audiences

Everything is driven by one map, so adding an audience or a destination is a data change, not new code:

```hcl
audiences = {
  platform = {
    client_cidr           = "10.100.0.0/22"
    split_tunnel          = true
    saml_provider_arn     = "..."           # IAM SAML provider for this audience's IdP app
    portal_saml_provider_arn = null         # optional self-service portal
    saml_group_id         = null            # optional: authorize only this IdP group
    destinations          = []              # CIDRs beyond the associated VPC
    egress                = [{ protocol = "tcp", port = 443 }, { protocol = "udp", port = 53 }, { protocol = "tcp", port = 53 }]
    session_timeout_hours = 8
  }
}
```

### Routes and authorization rules

- Client VPN needs one route per associated subnet per destination. Routes are built with `setproduct(subnets,
  destinations)`, with the `/` in the CIDR replaced in each map key.
- When a subnet is associated, AWS adds the route to the VPC's own CIDR by itself. Declaring it again fails with
  `InvalidClientVpnDuplicateRoute`. So the VPC CIDR is never in the route set.
- Authorization rules are separate from routes and still need the VPC CIDR. The module computes
  `authorization = destinations + VPC CIDR`, so the two sets cannot drift apart.
- Route create and delete operations are slow, so the routes have explicit 10-minute timeouts.

### DNS

The endpoint sets DNS servers for its clients. The default is the VPC resolver, which is the VPC CIDR base plus 2
(`10.0.0.2` in the lab). Without it, private hosted zones do not resolve over the tunnel. One example is the
private EKS API name, which AWS resolves only inside the cluster's VPC. The tunnel then connects, but `kubectl`
cannot find the API.

### Certificates and SAML

- The server certificate is an input (`server_certificate_arn`). It can be an ACM public certificate or an
  imported one. SAML endpoints need no client certificates.
- Each audience needs its own SAML app in the IdP:
  - client sign-in app: ACS URL `http://127.0.0.1:35001`, audience `urn:amazon:webservices:clientvpn`
  - optional self-service portal app: ACS URL `https://self-service.clientvpn.amazonaws.com/api/auth/sso/saml`
- An IAM SAML provider is created from each app's metadata. The metadata is read from SSM Parameter Store and is
  never kept in Git.
- IAM Identity Center can create custom SAML 2.0 apps in the console only (the `CreateApplication` API supports
  only OAuth apps). The guide `docs/idp/identity-center.md` lists the exact console steps. Guides for other IdPs
  are welcome as contributions.

### Security groups

Each endpoint has its own security group:
- Egress goes only to the audience's destinations and ports.
- Target resources reference this security group as a source, never the client CIDR.

Client VPN translates each client's address to the IP of the endpoint's network interface in the subnet, so the
VPC sees that network interface. Its security group is the reliable identity of the audience inside the VPC.

### Client connect handler (optional)

The handler is a Lambda function that runs on every connect and can refuse the connection. Its name must start
with `AWSClientVPN-`.
- The lab policy: a minimum AWS VPN Client version and a list of allowed operating systems.
- Every decision is logged.
- Limits: the handler sees only what the client sends (version, platform, public IP, user name). It is not a
  device-health check. That needs MDM.

### Logging

- Each endpoint gets its own CloudWatch log group with a set retention.
- Logs are encrypted with an optional KMS key. When none is given, CloudWatch's default encryption is used.
- `docs/runbooks/queries.md` holds Logs Insights queries, such as who connected and for how long.

## 5. The lab (terraform/)

| Setting | Value | Why |
|---|---|---|
| Account, Region | lab account, us-east-1 | same as the platform it serves |
| VPC | `platform-dev` (10.0.0.0/16), looked up by its Name tag | |
| Associated subnet | `platform-dev-private-us-east-1a` only | one association is $0.10/h; the module supports more |
| Audience `platform` | `10.100.0.0/22`, split tunnel, egress 443 and 53 to the VPC, 8 h sessions | runs every lab day |
| Audience `developers` | `10.100.4.0/22`, split tunnel, no route or rule to the EKS API | created for about one hour, for the negative test |
| DNS | `10.0.0.2` | resolves the private EKS endpoint name |
| IdP | IAM Identity Center in the lab account; one client app and one portal app for `platform`, one client app for `developers` | |
| Server certificate | ACM public certificate for a subdomain of the author's domain, DNS-validated by a CNAME at the DNS host | no private key to store; free; kept between days |
| EKS access | one ingress rule on the cluster security group: TCP 443 from the `platform` VPN security group | created and destroyed with the VPN; `eks-platform-infra` is not changed |

The client CIDRs avoid the platform VPCs: 10.0.0.0/16 (dev), 10.1.0.0/16 (qa) and 10.2.0.0/16 (prod).

### Order of operations

1. The platform network and cluster are applied first, from the other repository.
2. `terraform/vpn` is applied through the GitHub Actions workflow (workflow_dispatch on main).
3. `scripts/get-client-config.sh` downloads the day's `.ovpn` file. The endpoint DNS name changes every day.
4. Work.
5. `terraform/vpn` is destroyed through the destroy workflow, before the platform.
6. `scripts/teardown-check.sh` confirms that no endpoint, network interface or rule is left.

`terraform/identity` (the certificate and SAML providers) stays between days, at about $0.

### State and CI

- The repository has its own state bucket and its own plan and apply roles, created by `terraform/bootstrap`.
- The account's existing GitHub OIDC provider is looked up, not created again.
- Plans run on pull requests and are posted as a comment, with the account ID replaced by `<account-id>`.
- Apply and destroy run from main by workflow_dispatch.
- Role ARNs and bucket names are stored as GitHub secrets.

## 6. Cost (us-east-1, list prices checked 2026-12-20, re-checked before each apply)

| Item | Price | Lab use |
|---|---|---|
| Client VPN endpoint association | $0.10 per subnet per hour | one association for `platform` |
| Client VPN connection | $0.05 per connection per hour | one user |
| Public IPv4 address | about $0.005 per connection per hour | |
| CloudWatch Logs, Lambda, SSM standard parameters, ACM public certificate, IAM SAML providers | about $0 at lab volume | |

A working session of four hours costs about $0.62. The one-hour `developers` test adds about $0.155. Real
figures from the bill are added after each run.

## 7. Evidence to capture (real runs only)

- Time from apply to a usable connection. Time for destroy.
- `kubectl get nodes` over the `platform` endpoint, and a timeout over the `developers` endpoint.
- Name resolution of the EKS endpoint with and without the DNS setting.
- A connection refused by the connect handler, and its log line.
- A connection log query showing user, start time and duration.
- The actual cost of a lab day from Cost Explorer.

## 8. ADRs (docs/adr)

1. AWS Client VPN with SAML single sign-on, over mutual TLS client certificates.
2. MFA is enforced at the IdP, not in AWS.
3. One endpoint per audience, over one shared endpoint with group rules.
4. The VPN associates directly with the target VPC, over a hub VPC with peering (the private EKS DNS name resolves
   only inside its VPC).
5. Split tunnel by default; full tunnel per audience when needed.
6. Authorization rules derived from routes plus the VPC CIDR; the VPC route is never declared.
7. Targets allow the VPN security group as a source, not the client CIDR.
8. SAML metadata in SSM Parameter Store, not in Git.
9. ACM public server certificate with DNS validation, over an imported self-signed certificate.
10. A persistent identity stack and a daily endpoint stack.
11. Client connect handler for client policy; named as not a device-health check.
12. Own module written as plain resources, used by Git source (not published to the Terraform Registry, which needs the module at the repo root); no community modules.
13. Own state bucket and CI roles; the existing GitHub OIDC provider is reused.

## 9. Limits (stated in the README)

- Network-level access, not per-app access. AWS Verified Access is the per-app option and is not built here.
- No device-health check; the connect handler sees only what the client reports.
- Creating the IdP apps is a manual console step in IAM Identity Center.
- The lab uses one Availability Zone; production would associate one subnet per AZ.
- Single account; production would run the VPN in a shared network account and reach other accounts.
- Changing an audience's client CIDR replaces its endpoint.
- Connection steps are tested on Windows; macOS and Linux steps are marked untested until verified.
- Built to common security controls, not certified against any standard.
