#!/usr/bin/env bash
# Runs "terraform init -backend=false" and "terraform validate" in the modules, every example
# and every Terraform root. No backend and no AWS access are needed. Used by CI and runnable
# locally in Git Bash.
set -euo pipefail

cd "$(dirname "$0")/.."

# A directory counts if it holds at least one .tf file.
mapfile -t dirs < <(find . -name '*.tf' -not -path '*/.terraform/*' -not -path './.git/*' -exec dirname {} \; 2>/dev/null | sort -u)

if [ "${#dirs[@]}" -eq 0 ]; then
  echo "No Terraform code yet, nothing to validate."
  exit 0
fi

for dir in "${dirs[@]}"; do
  echo "::group::${dir}"
  terraform -chdir="${dir}" init -backend=false -input=false
  terraform -chdir="${dir}" validate
  echo "::endgroup::"
done
