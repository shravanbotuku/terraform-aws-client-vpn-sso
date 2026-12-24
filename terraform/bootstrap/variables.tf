# No defaults: every value comes from params/<env>/terraform.tfvars.

variable "region" {
  description = "AWS region for the state bucket."
  type        = string
}

variable "project" {
  description = "Project name, used as the first part of every resource name, e.g. \"client-vpn\"."
  type        = string
}

variable "environment" {
  description = "Environment this account serves: dev, qa or prod."
  type        = string

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "environment must be dev, qa or prod."
  }
}

variable "platform_name" {
  description = "Name of the VPC and EKS cluster the VPN connects to. The apply role may use only these."
  type        = string
}

variable "noncurrent_version_days" {
  description = "Days to keep old versions of each state file."
  type        = number
}

variable "github_repository" {
  description = "Repository allowed to use the CI roles, as GitHub writes it in the token subject: \"owner@owner-id/name@repo-id\"."
  type        = string
}

variable "github_repository_name" {
  description = "Plain owner/name of the repository, used only for the Repository tag."
  type        = string
}

variable "create_github_oidc_provider" {
  description = "true: create the GitHub OIDC provider. false: use the one the account already has (an account can have only one)."
  type        = bool
}
