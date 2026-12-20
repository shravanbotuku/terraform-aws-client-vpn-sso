#!/usr/bin/env bash
# Checks that this machine is ready to work with the module and the lab. Read-only: it creates nothing.
#   AWS_PROFILE=<profile> scripts/preflight.sh
# Environment: AWS_PROFILE (required), AWS_REGION (default us-east-1).
set -euo pipefail

region="${AWS_REGION:-us-east-1}"
fail=0

check_tool() {
  if command -v "$1" >/dev/null 2>&1; then
    echo "ok       $1: $("$1" "${2:---version}" 2>&1 | head -n 1)"
  else
    echo "MISSING  $1 ($3)"
    fail=1
  fi
}

check_tool git --version "required"
check_tool terraform version "required"
check_tool aws --version "required"
check_tool kubectl "version --client" "needed to test access to the private cluster"

if [ -z "${AWS_PROFILE:-}" ]; then
  echo "MISSING  AWS_PROFILE is not set"
  exit 1
fi

# Shows which account and role the next command would use, so a wrong account is caught early.
# The account ID is hidden, so the output is safe to paste or screenshot.
if identity="$(aws sts get-caller-identity --region "${region}" --output text --query 'Arn' 2>&1)"; then
  echo "ok       AWS identity (profile ${AWS_PROFILE}, region ${region}): ${identity//[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]/<account-id>}"
else
  echo "FAILED   cannot call AWS with profile ${AWS_PROFILE}. Log in first (aws sso login --profile ${AWS_PROFILE})."
  fail=1
fi

exit "${fail}"
