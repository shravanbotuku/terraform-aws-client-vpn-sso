#!/usr/bin/env bash
#
# Warns before a certificate the VPN depends on expires:
#   - the server certificate in ACM
#   - the IdP signing certificate in each SAML metadata document in SSM
#
# Usage:
#   scripts/check-expiry.sh client-vpn-dev       # warn 30 days ahead
#   scripts/check-expiry.sh client-vpn-dev 60    # warn 60 days ahead
#
# Exits with 1 if anything needs renewing.

set -euo pipefail
export MSYS_NO_PATHCONV=1 # stop Git Bash rewriting "/client-vpn/..." as a path

name="${1:?usage: $0 <name> [warn-days]}"
warn_days="${2:-30}"
region="${AWS_REGION:-us-east-1}"
project="${name%-*}" # client-vpn-dev -> client-vpn
status=0

check() {
  local label="$1" expires="$2" days_left
  days_left=$((($(date -u -d "$expires" +%s) - $(date -u +%s)) / 86400))

  if [ "$days_left" -lt "$warn_days" ]; then
    echo "RENEW  $label expires in $days_left days"
    status=1
  else
    echo "ok     $label expires in $days_left days"
  fi
}

# Server certificate
arn="$(aws resourcegroupstaggingapi get-resources --region "$region" \
  --resource-type-filters acm:certificate --tag-filters "Key=Name,Values=${name}-server" \
  --query 'ResourceTagMappingList[0].ResourceARN' --output text | tr -d '\r')"

if [ "$arn" = "None" ] || [ -z "$arn" ]; then
  echo "MISSING  server certificate, run scripts/issue-server-cert.sh $name"
  status=1
else
  expires="$(aws acm describe-certificate --region "$region" --certificate-arn "$arn" \
    --query 'Certificate.NotAfter' --output text | tr -d '\r')"
  check "server certificate" "$expires"
fi

# SAML metadata
params="$(aws ssm get-parameters-by-path --region "$region" --path "/${project}/saml/" \
  --recursive --query 'Parameters[].Name' --output text | tr -d '\r' | tr '\t' '\n')"

for param in $params; do
  metadata="$(aws ssm get-parameter --region "$region" --name "$param" \
    --query 'Parameter.Value' --output text | tr -d '\r\n')"

  # Take the base64 text between the first <...X509Certificate> tags.
  cert="$(echo "$metadata" | sed -n 's/.*<[^>/]*X509Certificate>\([^<]*\)<.*/\1/p')"
  if [ -z "$cert" ]; then
    echo "UNKNOWN  no certificate found in $param"
    status=1
    continue
  fi

  expires="$({
    echo "-----BEGIN CERTIFICATE-----"
    echo "$cert" | fold -w 64
    echo "-----END CERTIFICATE-----"
  } | openssl x509 -noout -enddate | cut -d= -f2)"
  check "$param" "$expires"
done

exit "$status"
