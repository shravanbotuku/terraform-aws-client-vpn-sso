# client-vpn module

Creates one AWS Client VPN endpoint per audience. Users sign in through a SAML identity provider.

Each audience gets:

- a Client VPN endpoint
- a security group (allow it on the resources the audience should reach)
- a CloudWatch log group for connection logs
- subnet associations, authorization rules and routes

## Example

```hcl
module "client_vpn" {
  source = "github.com/shravanbotuku/terraform-aws-client-vpn-sso//terraform/modules/client-vpn?ref=<tag>"

  name_prefix            = "client-vpn-dev"
  vpc_id                 = "vpc-..."
  subnet_ids             = ["subnet-..."]
  server_certificate_arn = "arn:aws:acm:..."

  audiences = {
    platform = {
      client_cidr       = "10.100.0.0/22"
      saml_provider_arn = "arn:aws:iam::...:saml-provider/..."
    }
  }
}
```

### Two audiences

Each one gets its own endpoint and security group. Here `platform` also reaches a second network, and the
networks of `developers` are open to one identity provider group only:

```hcl
  audiences = {
    platform = {
      client_cidr       = "10.100.0.0/22"
      saml_provider_arn = "arn:aws:iam::...:saml-provider/platform"
      destinations      = ["172.16.0.0/16"] # for example a peered VPC
    }

    developers = {
      client_cidr       = "10.100.4.0/22"
      saml_provider_arn = "arn:aws:iam::...:saml-provider/developers"
      saml_group_id     = "<group id>"
    }
  }
```

## Audience fields

| Field | Default | Meaning |
|---|---|---|
| `client_cidr` | required | Addresses given to clients. /12 to /22, and must not overlap the VPC. |
| `saml_provider_arn` | required | IAM SAML provider for the VPN client app. |
| `portal_saml_provider_arn` | `null` | IAM SAML provider for the self-service portal. `null` turns the portal off. |
| `split_tunnel` | `true` | `true` sends only VPN networks through the tunnel. `false` sends everything. |
| `session_timeout_hours` | `8` | 8, 10, 12 or 24. Users sign in again after this. |
| `destinations` | `[]` | Extra networks to reach, such as a peered VPC. The VPC itself is always included. |
| `saml_group_id` | `null` | Only this IdP group can reach the audience's networks. `null` allows every signed-in user. Who can sign in is decided by the app assignment in the IdP. |
| `dns_servers` | VPC resolver | DNS servers for clients. The default resolves private DNS names in the VPC. |
| `egress` | 443/tcp, 53/tcp, 53/udp | Ports the endpoint's security group may send to. Add a port (for example 5432/tcp for PostgreSQL) to reach more than the cluster API. |

## Notes

- You do not need to add a route for the VPC. AWS adds it when a subnet is associated.
- Changing `client_cidr` replaces the endpoint, and its DNS name changes. Clients need a new configuration file.
- Run the tests with `terraform init -backend=false && terraform test`. They need no AWS account.
