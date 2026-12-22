#!/usr/bin/env bash
# Prints the Terraform roots that a change affects, as a JSON array for a GitHub
# Actions matrix, e.g. ["identity","vpn"]. Prints [] when none are affected.
#   scripts/changed-roots.sh <base-commit> <head-commit>
# A root counts when it has .tf files and either its own files changed, a module
# it uses changed, or the plan/apply workflows changed (then every root is planned).
# The bootstrap root is left out: it is applied by hand, with a local state file.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <base-commit> <head-commit>" >&2
  exit 2
fi
base="$1"
head="$2"

cd "$(dirname "$0")/.."

roots=(identity vpn)
# Which root uses which module.
declare -A module_root=([client-vpn]=vpn)

mapfile -t files < <(git diff --name-only "${base}" "${head}")

all=false
for f in "${files[@]}"; do
  case "${f}" in
    .github/workflows/terraform-*.yml | scripts/changed-roots.sh) all=true ;;
  esac
done

selected=()
for r in "${roots[@]}"; do
  # Skip roots that have no Terraform code yet.
  if [ -z "$(find "terraform/${r}" -maxdepth 1 -name '*.tf' 2>/dev/null)" ]; then
    continue
  fi

  hit="${all}"
  for f in "${files[@]}"; do
    case "${f}" in
      "terraform/${r}/"*) hit=true ;;
    esac
    for m in "${!module_root[@]}"; do
      if [ "${module_root[${m}]}" = "${r}" ]; then
        case "${f}" in
          "terraform/modules/${m}/"*) hit=true ;;
        esac
      fi
    done
  done

  if [ "${hit}" = true ]; then
    selected+=("${r}")
  fi
done

json="["
sep=""
for r in "${selected[@]}"; do
  json="${json}${sep}\"${r}\""
  sep=","
done
echo "${json}]"
