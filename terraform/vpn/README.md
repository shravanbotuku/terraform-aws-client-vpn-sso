# vpn

The daily part: Client VPN endpoints for the lab, created each working day and destroyed at the end of it.
It calls the module in `../modules/client-vpn`.

| Created | Notes |
|---|---|
| One Client VPN endpoint per audience in `params/<env>`, associated with the subnets listed there | $0.10 per association-hour, plus $0.05 per connection-hour |
| One security group per audience | free |
| One ingress rule on the EKS cluster security group, TCP 443, source the audience's VPN security group | only for audiences with `eks_api_access = true`; destroyed with the VPN |

It looks up, by name: the platform VPC and subnets, the EKS cluster, the imported server certificate and the SAML
providers made by `terraform/identity`. Nothing is written down that contains the account ID.

## Day routine

1. The platform network and cluster are applied first (the other repository).
2. Apply this root: workflow `terraform-apply`, action `apply`, root `vpn`. Read the plan in the run summary, then approve it.
3. `AWS_PROFILE=lab-admin scripts/get-client-config.sh client-vpn-dev platform`, import the file in the AWS VPN Client.
4. Connect (browser sign-in with MFA), then `aws eks update-kubeconfig --name platform-dev` and `kubectl get nodes`.
5. At the end: workflow `terraform-apply`, action `destroy`, root `vpn`, **before** the platform is destroyed. Destroy any stack whose security group rule refers to the VPN group (for example a database) first, or AWS refuses to delete the group.
6. `AWS_PROFILE=lab-admin scripts/teardown-check.sh client-vpn-dev platform-dev` must print only `clean`.
