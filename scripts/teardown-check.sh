#!/usr/bin/env bash
#
# Checks that nothing billable from the vpn root is left after a destroy.
#
# Usage:
#   scripts/teardown-check.sh client-vpn-dev platform-dev
#
# The server certificate and SAML providers are meant to stay, so they are
# not checked. Exits with 1 if anything is left.

set -euo pipefail
export MSYS_NO_PATHCONV=1 # stop Git Bash rewriting "/client-vpn/..." as a path

name="${1:?usage: $0 <name> <eks-cluster-name>}"
cluster="${2:?usage: $0 <name> <eks-cluster-name>}"
region="${AWS_REGION:-us-east-1}"
project="${name%-*}" # client-vpn-dev -> client-vpn
status=0

check() {
  local label="$1" count="$2"
  if [ "$count" -gt 0 ]; then
    echo "LEFT   $label: $count"
    status=1
  else
    echo "clean  $label"
  fi
}

# shellcheck disable=SC2016 # the backticks are JMESPath, not shell
count="$(aws ec2 describe-client-vpn-endpoints --region "$region" \
  --filters "Name=tag:Name,Values=${name}-*" \
  --query 'length(ClientVpnEndpoints[?Status.Code!=`deleted`])' --output text | tr -d '\r')"
check "VPN endpoints" "$count"

count="$(aws ec2 describe-security-groups --region "$region" \
  --filters "Name=group-name,Values=${name}-*-vpn" \
  --query 'length(SecurityGroups)' --output text | tr -d '\r')"
check "VPN security groups" "$count"

count="$(aws logs describe-log-groups --region "$region" \
  --log-group-name-prefix "/${project}/${name}-" \
  --query 'length(logGroups)' --output text | tr -d '\r')"
check "VPN log groups" "$count"

# The cluster's security group goes away with the cluster, and the rules in it too. Any other
# error, such as an expired login, must still stop the script.
if cluster_sg="$(aws eks describe-cluster --region "$region" --name "$cluster" \
  --query 'cluster.resourcesVpcConfig.clusterSecurityGroupId' --output text 2>&1 | tr -d '\r')"; then
  # shellcheck disable=SC2016 # the backticks are JMESPath, not shell
  count="$(aws ec2 describe-security-group-rules --region "$region" \
    --filters "Name=group-id,Values=${cluster_sg}" \
    --query 'length(SecurityGroupRules[?Description && contains(Description, `Client VPN`)])' \
    --output text | tr -d '\r')"
  check "VPN rules on the EKS cluster security group" "$count"
elif [[ "$cluster_sg" == *ResourceNotFoundException* ]]; then
  echo "clean  VPN rules on the EKS cluster security group (cluster $cluster does not exist)"
else
  echo "$cluster_sg" >&2
  exit 1
fi

exit "$status"
