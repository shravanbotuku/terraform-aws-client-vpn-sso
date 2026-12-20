#!/usr/bin/env bash
# Issues the Client VPN server certificate and imports it into ACM.
#
#   AWS_PROFILE=<profile> scripts/issue-server-cert.sh <name>        e.g. client-vpn-dev
#   AWS_PROFILE=<profile> scripts/issue-server-cert.sh <name> --dry-run   makes the files, imports nothing
#
# Why a private CA made fresh each time:
# - The VPN client trusts only the CA in its .ovpn file. A CA that signs nothing but this one server
#   certificate means no other certificate in the world can impersonate the endpoint.
# - Both private keys exist only in a temporary folder while this script runs. ACM keeps the server key;
#   the CA key is deleted right after signing, so it cannot be stolen later.
# - Renewing means running this script again: a new CA and server certificate are imported into the same
#   ACM certificate (same ARN), and clients pick up the new CA with the next .ovpn download, which the
#   lab does every day anyway.
#
# Environment: AWS_PROFILE (required unless --dry-run), AWS_REGION (default us-east-1),
# CERT_DAYS (default 397: about 13 months, so renewal is a yearly task).
set -euo pipefail

# Git Bash would turn "/CN=..." into a Windows path; this keeps arguments as written.
export MSYS_NO_PATHCONV=1

name="${1:?usage: $0 <name, e.g. client-vpn-dev> [--dry-run]}"
dry_run="${2:-}"
region="${AWS_REGION:-us-east-1}"
days="${CERT_DAYS:-397}"
server_cn="${name}-server"
tag_name="${name}-server"

work="$(mktemp -d)"
chmod 700 "${work}"
# Keys are removed however the script ends.
trap 'rm -rf "${work}"' EXIT
cd "${work}"

# 1. One-time CA. RSA 2048 matches the key types Client VPN accepts.
openssl req -x509 -new -newkey rsa:2048 -nodes -sha256 \
  -keyout ca.key -out ca.crt -days "$((days + 1))" \
  -subj "/CN=${name}-ca" \
  -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null

# 2. Server key and certificate, signed by that CA. serverAuth only: it cannot be used as a client certificate.
openssl req -new -newkey rsa:2048 -nodes -sha256 \
  -keyout server.key -out server.csr -subj "/CN=${server_cn}" 2>/dev/null

cat > server.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:${server_cn}
EOF

openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key \
  -set_serial "0x$(openssl rand -hex 16)" -days "${days}" -sha256 \
  -extfile server.ext -out server.crt 2>/dev/null

# 3. The CA key has done its only job. Delete it before anything else can go wrong.
rm -f ca.key ca.srl

openssl verify -CAfile ca.crt server.crt >/dev/null
not_after="$(openssl x509 -in server.crt -noout -enddate | cut -d= -f2)"
echo "Issued ${server_cn}, valid until ${not_after}"

if [ "${dry_run}" = "--dry-run" ]; then
  echo "Dry run: nothing imported."
  exit 0
fi

# 4. Import into ACM. If the certificate already exists (found by its Name tag), re-import into it,
#    so its ARN and everything that refers to it stay the same.
existing="$(aws resourcegroupstaggingapi get-resources --region "${region}" \
  --resource-type-filters acm:certificate \
  --tag-filters "Key=Name,Values=${tag_name}" \
  --query 'ResourceTagMappingList[0].ResourceARN' --output text | tr -d '\r')"

if [ -n "${existing}" ] && [ "${existing}" != "None" ]; then
  aws acm import-certificate --region "${region}" --certificate-arn "${existing}" \
    --certificate fileb://server.crt --private-key fileb://server.key \
    --certificate-chain fileb://ca.crt >/dev/null
  echo "Re-imported into the existing ACM certificate (tag Name=${tag_name})."
else
  aws acm import-certificate --region "${region}" \
    --certificate fileb://server.crt --private-key fileb://server.key \
    --certificate-chain fileb://ca.crt \
    --tags "Key=Name,Value=${tag_name}" "Key=Project,Value=${name}" \
    "Key=ManagedBy,Value=scripts/issue-server-cert.sh" >/dev/null
  echo "Imported a new ACM certificate (tag Name=${tag_name})."
fi
# The ARN is not printed: it contains the account ID. Terraform finds the certificate by its tag.
