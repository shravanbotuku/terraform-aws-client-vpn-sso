provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = var.project
      Environment = var.environment
      Layer       = "bootstrap"
      ManagedBy   = "terraform"
      Repository  = var.github_repository_name
    }
  }
}
