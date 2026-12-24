# bootstrap

Applied once per AWS account, by hand, before anything else. It creates what the other roots need:

| Resource | Purpose |
|---|---|
| S3 bucket `client-vpn-<env>-tfstate-<account-id>` | State of every root, as `<env>/<root>.tfstate`, and plans that wait for approval, deleted after a day. Versioned, encrypted, HTTPS only, never public, protected from `terraform destroy`. Locking uses a `.tflock` file in the same bucket (no DynamoDB). |
| GitHub OIDC provider | Looked up, not created: an account can have only one, and the lab account already has it. |
| Role `client-vpn-<env>-github-plan` | Plans, on pull requests and before each apply. Reads only what the `identity` and `vpn` roots look up. It writes only the lock file and the saved plan. Only pull requests in this repository and runs on `main` can use it. |
| Role `client-vpn-<env>-github-apply` | Apply `identity`, apply and destroy `vpn`. An exact list of actions, on VPN endpoints and security groups with this project's tags, plus one rule on the cluster's security group. No rights on IAM roles, so it cannot change its own, and it cannot delete logs or SAML providers. Only jobs in the GitHub environment `<env>`, which allows only `main`. |

Cost: about $0 (a few KB in S3; IAM is free). No budget is created here: the account already has the $25 budget.

## Where its state is kept

This root creates the bucket that holds the other state, so it cannot use that bucket the first time. The state
moves there in a second step, so it is versioned and not tied to one PC.

**First time, in a new account** (the bucket does not exist yet):

```bash
export AWS_PROFILE=<your profile>
cd terraform/bootstrap
mv backend.tf backend.tf.off      # use a local state file for this one apply
terraform init
terraform plan  -var-file=params/dev/terraform.tfvars -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
mv backend.tf.off backend.tf      # now point the root at the bucket it created
terraform init -migrate-state \
  -backend-config="bucket=$(terraform output -raw state_bucket_name)" \
  -backend-config="key=dev/bootstrap.tfstate"
```

Answer `yes` when it asks to copy the state. Check with `terraform state list`, then delete the local
`terraform.tfstate` and `terraform.tfstate.backup`.

**After that**, every run is the same as for the other roots:

```bash
terraform init -backend-config="bucket=<state bucket>" -backend-config="key=dev/bootstrap.tfstate"
terraform plan  -var-file=params/dev/terraform.tfvars -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

## After apply: GitHub settings

Role ARNs and the bucket name contain the account ID, so they live in GitHub **secrets**, never in Git or in
variables (Actions prints variables in its public logs). These commands send each value from Terraform to GitHub
without printing it. Run them in `terraform/bootstrap`:

```bash
# Repository secrets, for the plan jobs
terraform output -raw plan_role_arn     | gh secret set AWS_PLAN_ROLE_ARN_DEV
terraform output -raw state_bucket_name | gh secret set TF_STATE_BUCKET_DEV

# Secrets of the environment "dev", for the apply job
terraform output -raw apply_role_arn    | gh secret set AWS_APPLY_ROLE_ARN --env dev
terraform output -raw state_bucket_name | gh secret set TF_STATE_BUCKET --env dev
```

In the repository's **Settings**, **Environments**, `dev`:

- **Deployment branches:** only `main`.
- **Required reviewers:** at least one person. Without a reviewer, `terraform-apply` does not wait for approval.
