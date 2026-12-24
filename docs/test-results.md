# Test results

What was tested, how, and what came back. All tests ran on 2026-12-24 (UTC) from one Windows laptop, against a private
EKS cluster in a lab account. User names, account IDs and the API host name are replaced by `<...>`.

## Who reaches what

| | No VPN | Developers VPN | Platform VPN |
|---|---|---|---|
| Public website | loads | loads | loads |
| ArgoCD and Grafana | no answer | sign-in page | sign-in page |
| Staff app | no answer | **opens, it has no login** | opens |
| EKS API | no answer | **no answer** | nodes `Ready` |

The developers test used a user who belongs to the developers group and nothing else.

### EKS API without the VPN

Public DNS gives the private addresses to anyone, but there is no path to them.

```text
2026-12-24T12:19:04Z
$ nslookup <api-host> 1.1.1.1
Addresses:  10.0.46.12
            10.0.26.125

$ kubectl get nodes --request-timeout=10s
Unable to connect to the server: net/http: request canceled while waiting for connection
```

### EKS API on the platform VPN

```text
2026-12-24T12:29:07Z
$ kubectl get nodes
NAME                          STATUS   ROLES    AGE   VERSION
ip-10-0-40-240.ec2.internal   Ready    <none>   18m   v1.36.7-eks-609cc31
ip-10-0-56-95.ec2.internal    Ready    <none>   18m   v1.36.7-eks-609cc31
```

### EKS API on the developers VPN

The tunnel works, because the VPC's own resolver answers. The cluster does not. The laptop held an AWS administrator
role during this test, and that did not help: the network refuses first.

```text
2026-12-24T12:33:54Z
$ nslookup <api-host> 10.0.0.2
Addresses:  10.0.26.125
            10.0.46.12

$ kubectl get nodes --request-timeout=10s
Unable to connect to the server: net/http: request canceled while waiting for connection
```

The cluster's security group had one rule on 443, `EKS API from Client VPN (platform)`.

### A developer on the platform VPN

IAM Identity Center refuses the sign-in, so there is never a session.

![Application sign in error: No access](images/sign-in-refused.png)

### Internal tools

```text
2026-12-24T14:04Z  no VPN          ArgoCD, Grafana, staff app   connection timed out
2026-12-24T14:17Z  developers VPN  ArgoCD, Grafana              HTTP 200, sign-in page
2026-12-24T14:20Z  developers VPN  ArgoCD and Grafana APIs      HTTP 401 without a sign-in
2026-12-24T14:20Z  developers VPN  staff app                    HTTP 200, no login
```

![The ArgoCD sign-in page on the developers VPN](images/argocd-sign-in-developers-vpn.png)

The staff app shares its load balancer with ArgoCD and Grafana. Opening the load balancer to the developers VPN also
opened the staff app. This is a known gap in the platform, not a result to copy. Only opening the page was tested:
the queue was empty, so nothing was approved or rejected.

![The staff app on the developers VPN. Its footer says there is no staff login](images/staff-app-no-login.png)

## MFA

- The test user, in a new private browser window, was asked for a password and an MFA code.
- A user whose browser was already signed in was asked for nothing.
- After signing out everywhere, the same user was asked for both.

![The MFA page, and the AWS VPN Client once it is connected](images/mfa-then-connected.png)

The VPN accepts any session that Identity Center accepts. The length of that session is part of the VPN's security.

## Connection logs

Every event was compared by its ID, not only by the total.

| When | Events, platform | Events, developers | Earlier events missing |
|---|---|---|---|
| Before the first destroy | 23 | 5 | |
| After the first destroy | 23 | 5 | 0 |
| After the rebuild | 23 | 5 | 0 |
| After more tests and a second destroy | 48 | 16 | 0 |

![The log stream belongs to the code that stays](images/vpn-logs.png)

**The log has no name for a sign-in that is not finished.** The username is `N/A` until the sign-in succeeds. A refused
person appears in CloudTrail instead, as a `Federate` event with error `403` and the user's ID:

```bash
aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=Federate \
  --query "Events[].CloudTrailEvent" --output text | tr '\t' '\n' | grep '"errorCode":"403"'
```

The two refusals of the test user on the platform VPN are there, at 12:36:10 and 12:36:12. The event does not name the
app.

## Build and destroy times

Two endpoints, 16 resources. Measured from the start to the end of the apply job in GitHub
Actions, after the approval:

| Step | Time |
|---|---|
| First build | 8 min 32 s |
| of which the subnet associations | 6 min 24 s and 6 min 44 s, at the same time |
| First destroy | 6 min 51 s |
| Rebuild | 7 min 45 s |
| Second destroy | 7 min 28 s |

After the second destroy, `scripts/teardown-check.sh` found no endpoints, security groups or cluster rules left.

A destroy waits for approval in the same way as a build:

![A destroy waiting for approval](images/destroy-waiting-for-approval.png)

## Not tested

- macOS and Linux.
- More than one Availability Zone.
- A full tunnel (`split_tunnel = false`).
- PostgreSQL through the VPN. The port is open for the platform audience, but no database existed that day.
- Signing in to ArgoCD as someone without rights in it.
- What happens to an open connection when its user is removed from the group.
