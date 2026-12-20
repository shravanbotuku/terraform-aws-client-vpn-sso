# bootstrap

Applied once per AWS account, by hand, before anything else. It creates what the other roots need:

| Resource | Purpose |
|---|---|
| S3 bucket `client-vpn-<env>-tfstate-<account-id>` | State of the other roots, as `<env>/<root>.tfstate`. Versioned, encrypted, HTTPS only, never public, protected from `terraform destroy`. Locking uses a `.tflock` file in the same bucket (no DynamoDB). |
| GitHub OIDC provider | Looked up, not created: an account can have only one, and the lab account already has it. |
| Role `client-vpn-<env>-github-plan` | Pull request plans. Read-only, plus writing the lock file. Only pull requests in this repository can use it. |
| Role `client-vpn-<env>-github-apply` | Apply and destroy. Limited to Client VPN, EC2 networking, ACM, logs, one Lambda name prefix, named IAM roles and SAML providers, and SSM parameters under `/client-vpn/`. Only jobs in the GitHub environment `<env>`, which allows only `main`. |

Cost: about $0 (a few KB in S3; IAM is free). No budget is created here: the account already has the $25 budget.

## Why its state is local

This root creates the bucket that holds the other state, so its own state stays in a local file. Keep that file
safe; if it is lost, the resources still exist and can be brought back with `terraform import`.

## Use

```bash
export AWS_PROFILE=lab-admin
cd terraform/bootstrap
terraform init
terraform plan  -var-file=params/dev/terraform.tfvars -out=bootstrap.tfplan
terraform apply bootstrap.tfplan
```

## After apply: GitHub settings

Role ARNs and the bucket name contain the account ID, so they live in GitHub **secrets**, never in Git or in
variables (Actions prints variables in its public logs). `scripts/set-github-secrets.sh` sets them from the
outputs without printing them.
