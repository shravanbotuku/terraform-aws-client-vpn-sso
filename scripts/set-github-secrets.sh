#!/usr/bin/env bash
# Sets the GitHub secrets that the plan, apply and destroy workflows need, from the outputs of the
# bootstrap root. Values go straight from Terraform to "gh secret set" and are never printed.
#   AWS_PROFILE=<profile> scripts/set-github-secrets.sh [gh-command]
# Needs: terraform, aws, and a logged-in gh (default: gh on PATH, or pass the path as the first argument).
set -euo pipefail

gh_cmd="${1:-gh}"
repo="shravanbotuku/terraform-aws-client-vpn-sso"
cd "$(dirname "$0")/../terraform/bootstrap"

account_id="$(aws sts get-caller-identity --query Account --output text)"
plan_role="$(terraform output -raw plan_role_arn)"
apply_role="$(terraform output -raw apply_role_arn)"
bucket="$(terraform output -raw state_bucket_name)"

# Repository secrets: read by pull request plans, which run outside any environment.
printf '%s' "${account_id}" | "${gh_cmd}" secret set AWS_ACCOUNT_ID -R "${repo}"
printf '%s' "${plan_role}" | "${gh_cmd}" secret set AWS_PLAN_ROLE_ARN_DEV -R "${repo}"
printf '%s' "${bucket}" | "${gh_cmd}" secret set TF_STATE_BUCKET_DEV -R "${repo}"

# Environment secrets: read by apply and destroy, which run in the "dev" environment (main branch only).
printf '%s' "${apply_role}" | "${gh_cmd}" secret set AWS_APPLY_ROLE_ARN -R "${repo}" --env dev
printf '%s' "${bucket}" | "${gh_cmd}" secret set TF_STATE_BUCKET -R "${repo}" --env dev

echo "Secrets set (values not shown). Check names with: ${gh_cmd} secret list -R ${repo}"
