# Values come from params/<env>/terraform.tfvars.

variable "region" {
  description = "AWS region."
  type        = string
}

variable "project" {
  description = "Project name, used in resource names and SSM paths."
  type        = string
}

variable "environment" {
  description = "dev, qa or prod."
  type        = string

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "environment must be dev, qa or prod."
  }
}

variable "github_repository_name" {
  description = "owner/name of this repository, used for tagging."
  type        = string
}

variable "saml_audiences" {
  description = "Audiences whose VPN client SAML metadata is in SSM at /<project>/saml/<audience>/client."
  type        = set(string)
}

variable "saml_portal_audiences" {
  description = "Audiences whose portal SAML metadata is in SSM at /<project>/saml/<audience>/portal."
  type        = set(string)
}

variable "log_retention_days" {
  description = "How long to keep the VPN connection logs."
  type        = number
}
