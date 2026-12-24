# Troubleshooting

Common problems and what to check. Items marked "seen" happened in the lab run; the others are known AWS behavior
and are not yet reproduced here.

## The VPN connects but `kubectl` hangs

Check, in this order:

1. **DNS.** Does the API name resolve to a private address while connected?
   `Resolve-DnsName <api-host>` in PowerShell should return `10.x` addresses. If not, the endpoint has no DNS
   server set. The module defaults to the VPC resolver (VPC base address + 2).
2. **Security group.** The cluster security group must allow TCP 443 from the endpoint's security group. In the
   lab this rule is created by `terraform/vpn`.
3. **Authorization rule.** The endpoint must authorize the VPC range.
4. **Wrong VPN.** `kubectl` hangs the same way when you are not connected at all. With a 10 second
   `--request-timeout` it fails with "Client.Timeout exceeded".

## `kubectl` says Unauthorized

The VPN path is fine. The AWS role you use needs an EKS access entry on the cluster. This is set in the platform
repository, not here.

## Sign-in fails in the browser after connecting

- The SAML app must be assigned to a user or group that includes you ("Require assignments" is on by default).
- The app's ACS URL must be `http://127.0.0.1:35001` and the audience `urn:amazon:webservices:clientvpn`.
- The attribute mappings `Subject` and `memberOf` must exist (see [identity-center.md](identity-center.md)).

## `InvalidClientVpnDuplicateRoute` on apply

The module must not add a route for the VPC's own range. AWS adds it when a subnet is associated. The module
skips it. If you see this error, a custom `destinations` entry probably overlaps an existing route.

## `terraform plan` of `identity` or `vpn` fails: "empty result" or "couldn't find resource"  (seen)

These are on purpose, so a missing prerequisite fails early:

- "reading ACM Certificates: empty result": the server certificate is not imported. Run
  `scripts/issue-server-cert.sh`.
- "reading IAM SAML Provider ... couldn't find resource": apply `terraform/identity` first, with the audience in
  `saml_audiences`.

## Git Bash turns `/client-vpn/...` into a Windows path (seen)

Git Bash rewrites arguments that start with `/`. The scripts set `MSYS_NO_PATHCONV=1`. For commands you type
yourself, put `MSYS_NO_PATHCONV=1` in front.

## The AWS CLI output ends with a hidden `\r` on Windows (seen)

Text output can end with a carriage return, so a comparison such as `= "None"` fails. The scripts remove it with
`tr -d '\r'`.

## No events in the connection log group (seen)

Connection logs can arrive late. On 2026-12-20 the log stream was created about 17 minutes after the session
ended, and until then the group was empty. Wait 20 minutes before assuming logging is broken. Check that the
endpoint shows `ConnectionLogOptions.Enabled = true`. If the module created the log group, it is deleted with the
VPN. Pass `existing_log_destinations` to keep the logs after a destroy.

## `AccessDenied` or `UnauthorizedOperation` in a plan or apply workflow

The CI roles have an exact list of permissions (`terraform/bootstrap/ci_roles.tf`). The error names the action that
is missing. Add it there with the narrowest resource and condition, and apply `bootstrap` by hand. For example, an
audience with extra `destinations` needs the `ec2:*ClientVpnRoute` actions, which this lab does not use.

## Slow apply (seen)

The subnet association took 6 min 34 s in the lab run, and routes and rules can be slow too. The module sets
10-minute timeouts.

## Changing the log group of a running endpoint fails (seen)

Error: `InvalidParameterValue: Cloudwatch log stream cvpn-endpoint-... not found`. If AWS creates the log stream
itself, the provider keeps sending the old stream name when the log group changes, and AWS cannot find it in the
new group. The stream (`connections`) is now created by Terraform, so the group can be changed in place.

## `ResourceAlreadyExistsException` for the log stream on apply (seen)

On 2026-12-23 the `vpn` apply failed because the stream `connections` was already there. The stream belonged to the
`vpn` root then. AWS delivered a last event after the destroy and made the stream again, outside the Terraform state.
It happened again the same evening: destroyed at 20:36 UTC, back at 20:59 UTC. Each destroy had also deleted the
earlier events. The stream now belongs to `terraform/identity`, which is not destroyed with the VPN.

## A port works inside the VPC but not through the VPN

The endpoint's security group sends traffic to the VPC only on the ports listed in `egress`. The default is 443/tcp and
53 tcp and udp. Add the port to `egress` of the audience in `params/<env>/terraform.tfvars` and apply the `vpn` root.
The target (for example a database) must also allow the VPN security group in its own ingress rule.
