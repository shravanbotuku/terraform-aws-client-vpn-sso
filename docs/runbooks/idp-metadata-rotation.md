# Identity provider metadata: rotate

Each IAM SAML provider holds the metadata of one identity provider app, including the IdP's signing certificate.
When the IdP rotates that certificate, sign-ins fail until AWS has the new metadata.

`scripts/check-expiry.sh client-vpn-dev` reads every metadata document in SSM and prints `RENEW` when its signing
certificate has fewer than 30 days left.

## Steps (IAM Identity Center)

1. In the Identity Center console, open the app (for example `client-vpn-platform`). Under **IAM Identity Center
   metadata**, add a new certificate if Identity Center asks for one, then download the new metadata file.
2. Store it in SSM, replacing the old value:

   ```bash
   export AWS_PROFILE=lab-admin
   MSYS_NO_PATHCONV=1 aws ssm put-parameter --overwrite \
     --name /client-vpn/saml/platform/client \
     --type String --tier Intelligent-Tiering \
     --value file://client-vpn-platform-metadata.xml
   ```

   `MSYS_NO_PATHCONV=1` stops Git Bash from rewriting `/client-vpn/...` as a Windows path. Delete the local file after.
3. Run the `terraform-apply` workflow for the `identity` root. Its plan shows the SAML provider updated in place.
4. Connect once to confirm sign-in works, then make the new certificate active in Identity Center if it is not yet.

Repeat for each app (`client` and `portal`) of each audience.
