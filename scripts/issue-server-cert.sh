#!/usr/bin/env bash
#
# Creates the VPN server certificate and imports it into ACM.
#
# Usage:
#   scripts/issue-server-cert.sh client-vpn-dev            # create and import
#   scripts/issue-server-cert.sh client-vpn-dev --dry-run  # create only
#
# A new CA is made each time and signs only this one certificate. The CA key
# is deleted straight after, so nothing else can ever be signed by it.
# Run it again to renew. See docs/runbooks/server-certificate.md.

set -euo pipefail
export MSYS_NO_PATHCONV=1 # stop Git Bash rewriting "/CN=..." as a path

name="${1:?usage: $0 <name> [--dry-run]}"
mode="${2:-}"
region="${AWS_REGION:-us-east-1}"
days="${CERT_DAYS:-397}"
cn="${name}-server"

# Work in a private temp folder that is removed on exit, keys included.
workdir="$(mktemp -d)"
chmod 700 "$workdir"
trap 'rm -rf "$workdir"' EXIT
cd "$workdir"

# CA
openssl req -x509 -new -newkey rsa:2048 -nodes -sha256 -days "$((days + 1))" \
  -keyout ca.key -out ca.crt -subj "/CN=${name}-ca" \
  -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null

# Server certificate
openssl req -new -newkey rsa:2048 -nodes -sha256 \
  -keyout server.key -out server.csr -subj "/CN=${cn}" 2>/dev/null

cat >server.ext <<EXT
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:${cn}
EXT

openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -sha256 -days "$days" \
  -set_serial "0x$(openssl rand -hex 16)" -extfile server.ext -out server.crt 2>/dev/null

rm -f ca.key
openssl verify -CAfile ca.crt server.crt >/dev/null
echo "Created ${cn}, valid until $(openssl x509 -in server.crt -noout -enddate | cut -d= -f2)"

if [ "$mode" = "--dry-run" ]; then
  echo "Dry run, nothing imported."
  exit 0
fi

# Re-import into the existing certificate if there is one, so the ARN stays the same.
arn="$(aws resourcegroupstaggingapi get-resources --region "$region" \
  --resource-type-filters acm:certificate --tag-filters "Key=Name,Values=${cn}" \
  --query 'ResourceTagMappingList[0].ResourceARN' --output text | tr -d '\r')"

if [ "$arn" != "None" ] && [ -n "$arn" ]; then
  aws acm import-certificate --region "$region" --certificate-arn "$arn" \
    --certificate fileb://server.crt --private-key fileb://server.key \
    --certificate-chain fileb://ca.crt >/dev/null
  echo "Renewed the certificate in ACM."
else
  aws acm import-certificate --region "$region" \
    --certificate fileb://server.crt --private-key fileb://server.key \
    --certificate-chain fileb://ca.crt \
    --tags "Key=Name,Value=${cn}" "Key=Project,Value=${name}" >/dev/null
  echo "Imported the certificate into ACM."
fi
