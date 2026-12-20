#!/usr/bin/env bash
#
# Downloads the VPN client configuration for one audience.
#
# Usage:
#   scripts/get-client-config.sh client-vpn-dev platform
#
# Writes client-vpn-dev-platform.ovpn to the current folder. Import it into
# the AWS VPN Client. Run it after every apply: the endpoint address changes
# each time the endpoint is created.

set -euo pipefail

name="${1:?usage: $0 <name> <audience>}"
audience="${2:?usage: $0 <name> <audience>}"
region="${AWS_REGION:-us-east-1}"
file="${name}-${audience}.ovpn"

# shellcheck disable=SC2016 # the backticks are JMESPath, not shell
endpoint_id="$(aws ec2 describe-client-vpn-endpoints --region "$region" \
  --filters "Name=tag:Name,Values=${name}-${audience}" \
  --query 'ClientVpnEndpoints[?Status.Code!=`deleted`]|[0].ClientVpnEndpointId' --output text | tr -d '\r')"

if [ "$endpoint_id" = "None" ] || [ -z "$endpoint_id" ]; then
  echo "No endpoint named ${name}-${audience}. Apply the vpn root first." >&2
  exit 1
fi

aws ec2 export-client-vpn-client-configuration --region "$region" \
  --client-vpn-endpoint-id "$endpoint_id" \
  --query 'ClientConfiguration' --output text | tr -d '\r' >"$file"

# Accept only our server name, not any certificate signed by the CA in this file.
if ! grep -q '^verify-x509-name' "$file"; then
  echo "verify-x509-name ${name}-server name" >>"$file"
fi

echo "Saved $file"
