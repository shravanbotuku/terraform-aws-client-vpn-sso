terraform {
  required_version = "~> 1.14"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # No backend block: this root creates the state bucket that every other root
  # uses, so its own state stays in a local file (see README.md).
}
