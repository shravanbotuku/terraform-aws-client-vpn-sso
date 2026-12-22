# State lives in the bootstrap bucket. Bucket and key are passed at init, so
# the account ID stays out of Git:
#   terraform init -backend-config="bucket=<state bucket>" -backend-config="key=<env>/identity.tfstate"
terraform {
  backend "s3" {
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # lock with a .tflock file in the bucket, no DynamoDB table
  }
}
