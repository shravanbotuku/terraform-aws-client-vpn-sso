# No defaults: every value comes from params/<env>/terraform.tfvars.

variable "region" {
  description = "AWS region."
  type        = string
}

variable "project" {
  description = "Project name, used as the first part of every resource name and as the SSM path, e.g. \"client-vpn\"."
  type        = string
}

variable "environment" {
  description = "Environment: dev, qa or prod."
  type        = string

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "environment must be dev, qa or prod."
  }
}

variable "github_repository_name" {
  description = "Plain owner/name of the repository, used only for the Repository tag."
  type        = string
}


variable "saml_audiences" {
  description = "Audiences that already have a SAML app in the identity provider. For each one, the metadata of its VPN client app must be in SSM at /<project>/saml/<audience>/client (see docs/idp/identity-center.md). Empty on the first apply, before any app exists."
  type        = set(string)
}

variable "saml_portal_audiences" {
  description = "Audiences that also have a self-service portal app. Its metadata must be in SSM at /<project>/saml/<audience>/portal. The portal lets users download their own client configuration."
  type        = set(string)
}
