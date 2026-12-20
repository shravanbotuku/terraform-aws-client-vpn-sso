#!/usr/bin/env bash
# Warns before the VPN stops working because a certificate expired. Read-only.
#   AWS_PROFILE=<profile> scripts/check-expiry.sh <name> [warn-days]     e.g. client-vpn-dev 30
#
# Checks two things:
# - the Client VPN server certificate in ACM (renew: scripts/issue-server-cert.sh)
# - the signing certificate inside each identity provider app's SAML metadata in SSM
#   (renew: docs/runbooks/idp-metadata-rotation.md)
# Exits 1 if anything expires within warn-days (default 30), so CI or a cron job can alert on it.
set -euo pipefail

# Git Bash would turn "/client-vpn/saml/" into a Windows path; this keeps arguments as written.
export MSYS_NO_PATHCONV=1

name="${1:?usage: $0 <name, e.g. client-vpn-dev> [warn-days]}"
warn_days="${2:-30}"
region="${AWS_REGION:-us-east-1}"
project="${name%-*}" # client-vpn-dev -> client-vpn
now="$(date -u +%s)"
fail=0

report() { # <label> <expiry as text>
  local label="$1" expiry="$2" left
  left="$(( ( $(date -u -d "${expiry}" +%s) - now ) / 86400 ))"
  if [ "${left}" -lt "${warn_days}" ]; then
    echo "RENEW    ${label}: expires ${expiry} (${left} days)"
    fail=1
  else
    echo "ok       ${label}: expires ${expiry} (${left} days)"
  fi
}

# Server certificate, found by its Name tag.
arn="$(aws resourcegroupstaggingapi get-resources --region "${region}" \
  --resource-type-filters acm:certificate --tag-filters "Key=Name,Values=${name}-server" \
  --query 'ResourceTagMappingList[0].ResourceARN' --output text | tr -d '\r')"
if [ -z "${arn}" ] || [ "${arn}" = "None" ]; then
  echo "MISSING  server certificate ${name}-server (run scripts/issue-server-cert.sh ${name})"
  fail=1
else
  report "server certificate ${name}-server" \
    "$(aws acm describe-certificate --region "${region}" --certificate-arn "${arn}" \
      --query 'Certificate.NotAfter' --output text | tr -d '\r')"
fi

# Signing certificate in each SAML metadata document.
mapfile -t params < <(aws ssm get-parameters-by-path --region "${region}" \
  --path "/${project}/saml/" --recursive --query 'Parameters[].Name' --output text | tr -d '\r' | tr '\t' '\n' | sed '/^$/d')
for p in "${params[@]}"; do
  cert="$(aws ssm get-parameter --region "${region}" --name "${p}" --query 'Parameter.Value' --output text |
    tr -d '\n\r' | sed -n 's/.*<[^>/]*X509Certificate>\([^<]*\)<.*/\1/p')"
  if [ -z "${cert}" ]; then
    echo "UNKNOWN  ${p}: no X509Certificate found in the metadata"
    fail=1
    continue
  fi
  expiry="$(printf -- '-----BEGIN CERTIFICATE-----\n%s\n-----END CERTIFICATE-----\n' "$(printf '%s' "${cert}" | fold -w 64)" |
    openssl x509 -noout -enddate | cut -d= -f2)"
  report "identity provider signing certificate ${p}" "${expiry}"
done

exit "${fail}"
