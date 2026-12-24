variable "name_prefix" {
  description = "Prefix for all resource names, for example \"client-vpn-dev\"."
  type        = string
}

variable "vpc_id" {
  description = "The VPC the VPN connects to."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets to associate with each endpoint. Each one is billed per hour; use one per Availability Zone for high availability."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) > 0
    error_message = "Give at least one subnet."
  }
}

variable "server_certificate_arn" {
  description = "ACM certificate the endpoints present to clients."
  type        = string
}

variable "log_group_prefix" {
  description = "Prefix for the connection log groups."
  type        = string
  default     = "/client-vpn"
}

variable "log_retention_days" {
  description = "How long to keep connection logs."
  type        = number
  default     = 365
}

variable "log_kms_key_arn" {
  description = "KMS key for the log groups. Leave null to use the CloudWatch default encryption."
  type        = string
  default     = null
}

variable "banner_text" {
  description = "Message shown to users after they connect. Leave null for no banner."
  type        = string
  default     = null
}

variable "audiences" {
  description = "One VPN endpoint per audience. See the module README for each field."
  type = map(object({
    client_cidr              = string
    saml_provider_arn        = string
    portal_saml_provider_arn = optional(string)
    split_tunnel             = optional(bool, true)
    session_timeout_hours    = optional(number, 8)
    destinations             = optional(list(string), [])
    saml_group_id            = optional(string)
    dns_servers              = optional(list(string))
    egress = optional(list(object({
      protocol  = string
      from_port = number
      to_port   = number
      })), [
      { protocol = "tcp", from_port = 443, to_port = 443 },
      { protocol = "tcp", from_port = 53, to_port = 53 },
      { protocol = "udp", from_port = 53, to_port = 53 },
    ])
  }))

  validation {
    condition = alltrue([
      for a in values(var.audiences) :
      can(cidrhost(a.client_cidr, 0)) && contains(range(12, 23), try(tonumber(split("/", a.client_cidr)[1]), 0))
    ])
    error_message = "client_cidr must be a valid CIDR between /12 and /22."
  }

  validation {
    condition     = length(distinct([for a in values(var.audiences) : a.client_cidr])) == length(var.audiences)
    error_message = "Each audience needs its own client_cidr."
  }

  validation {
    condition     = alltrue([for a in values(var.audiences) : contains([8, 10, 12, 24], a.session_timeout_hours)])
    error_message = "session_timeout_hours must be 8, 10, 12 or 24."
  }
}

variable "existing_log_destinations" {
  description = "Log group and stream that already exist, by audience. The module creates both only for audiences not listed here. Use this to keep the logs when the VPN is destroyed: deleting a stream deletes its events."
  type = map(object({
    group  = string
    stream = string
  }))
  default = {}
}
