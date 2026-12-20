# State is kept in the bucket this root creates. The first apply uses a local file, because the bucket
# does not exist yet. Moving the state into the bucket afterwards is described in README.md.
terraform {
  backend "s3" {
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
