# Setting up IAM Identity Center as the identity provider

Each VPN audience needs its own SAML app in the identity provider. IAM Identity Center can create custom SAML 2.0
apps in the console only (its `CreateApplication` API supports OAuth apps only), so this is a manual step. Do it
once per audience.

The steps below use the audience `platform`. Repeat them with another name for each audience.

## 1. Create the SAML app

1. IAM Identity Center console, **Applications**, **Add application**.
2. Choose **I have an application I want to set up**, then **SAML 2.0**, then **Next**.
3. **Display name:** `client-vpn-platform` (any name; this one shows in the access portal).
4. Under **IAM Identity Center metadata**, download the **IAM Identity Center SAML metadata file**. Keep it out of
   the repository (`*metadata*.xml` is in `.gitignore`).
5. Under **Application metadata**, choose to type the values manually:
   - **Application ACS URL:** `http://127.0.0.1:35001`
   - **Application SAML audience:** `urn:amazon:webservices:clientvpn`
6. **Submit**.

## 2. Map the attributes

Open the app, **Actions**, **Edit attribute mappings**:

| User attribute in the application | Maps to | Format |
|---|---|---|
| `Subject` | `${user:email}` | `emailAddress` |
| `memberOf` | `${user:groups}` | `unspecified` |

`memberOf` sends the IDs of the user's Identity Center groups. Authorization rules can then allow one group only
(the module's `saml_group_id`).

## 3. Assign who may use it

Open the app, **Assign users and groups**, and assign the group for this audience (for example a `vpn-platform` group).
Only assigned users can sign in to this VPN endpoint.

## 4. Store the metadata in SSM

Terraform reads the metadata from SSM Parameter Store, so it is never kept in Git. With an AWS profile that may write
SSM parameters:

```bash
MSYS_NO_PATHCONV=1 aws ssm put-parameter \
  --name /client-vpn/saml/platform/client \
  --type String \
  --tier Intelligent-Tiering \
  --value file://client-vpn-platform-metadata.xml
```

`Intelligent-Tiering` keeps the parameter in the free standard tier when the file is under 4 KB, and moves it to the
advanced tier (a small monthly charge) only if it is larger. `MSYS_NO_PATHCONV=1` stops Git Bash from rewriting
`/client-vpn/...` as a Windows path. Then delete the local file.

## 5. Let Terraform create the SAML provider

Add the audience to `saml_audiences` in `terraform/identity/params/<env>/terraform.tfvars`:

```hcl
saml_audiences = ["platform"]
```

Open a pull request; its plan shows one `aws_iam_saml_provider`. After merging, apply the `identity` root.

## Optional: self-service portal app

The Client VPN self-service portal lets users sign in and download their own client configuration. It needs a second
SAML app per audience, because its ACS URL differs.

1. Repeat steps 1 to 3 with:
   - **Display name:** `client-vpn-platform-portal`
   - **Application ACS URL:** `https://self-service.clientvpn.amazonaws.com/api/auth/sso/saml`
   - **Application SAML audience:** `urn:amazon:webservices:clientvpn`
   - The same attribute mappings and the same group.
2. Store its metadata at `/client-vpn/saml/platform/portal`.
3. Add the audience to `saml_portal_audiences` and apply `identity`.

## Rotate the signing certificate

The metadata contains the IdP's signing certificate. `scripts/check-expiry.sh` warns 30 days before it expires; the
steps to replace it are below. If the IdP changes the certificate first, sign-ins fail until AWS has the new metadata.

1. In the Identity Center console, open the app (for example `client-vpn-platform`). Under **IAM Identity Center
   metadata**, add a new certificate if Identity Center asks for one, then download the new metadata file.
2. Store it in SSM with the command from step 4 and the extra option `--overwrite`. Then delete the local file.
3. Run the `terraform-apply` workflow for the `identity` root. Its plan shows the SAML provider updated in place.
4. Connect once to confirm that sign-in works, then make the new certificate active in Identity Center if it is not yet.

Repeat for each app (`client` and `portal`) of each audience.
