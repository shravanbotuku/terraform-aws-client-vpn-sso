# Values come from params/<env>/terraform.tfvars.

variable "region" {
  description = "AWS region."
  type        = string
}

variable "project" {
  description = "Project name, used in resource names."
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

variable "platform_name" {
  description = "Name of the VPC and the EKS cluster the VPN connects to."
  type        = string
}

variable "subnet_names" {
  description = "Name tags of the subnets to associate."
  type        = list(string)
}

variable "audiences" {
  description = "VPN audiences. Each one needs a SAML provider from terraform/identity."
  type = map(object({
    client_cidr           = string
    split_tunnel          = optional(bool, true)
    session_timeout_hours = optional(number)
    portal                = optional(bool, false)
    eks_api_access        = optional(bool, false)
    destinations          = optional(list(string), [])
    dns_servers           = optional(list(string))
    saml_group_id         = optional(string)
    egress = optional(list(object({
      protocol  = string
      from_port = number
      to_port   = number
    })))
  }))
}
