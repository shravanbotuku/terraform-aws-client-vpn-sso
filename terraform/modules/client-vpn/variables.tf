variable "name" {
  description = "Name prefix for every resource, e.g. \"client-vpn-dev\"."
  type        = string
}

variable "vpc_id" {
  description = "VPC that the endpoints join. Its own CIDR is always reachable: AWS adds that route when a subnet is associated."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets of that VPC to associate with each endpoint. One association bills per hour, so the lab uses one; production would use one per Availability Zone."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 1
    error_message = "Give at least one subnet."
  }
}

variable "server_certificate_arn" {
  description = "ACM certificate presented by every endpoint. SAML audiences need no client certificate."
  type        = string
}

variable "log_group_prefix" {
  description = "Prefix of the CloudWatch log groups, one per audience: <prefix>/<name>-<audience>."
  type        = string
  default     = "/client-vpn"
}

variable "log_retention_days" {
  description = "Days to keep connection logs. The default is one year, which many audit rules ask for; a lab can set less to save cost."
  type        = number
  default     = 365
}

variable "log_kms_key_arn" {
  description = "KMS key that encrypts the log groups. null uses CloudWatch's default encryption."
  type        = string
  default     = null
}

variable "banner_text" {
  description = "Text shown to users when they connect. null shows no banner."
  type        = string
  default     = null
}

variable "audiences" {
  description = <<-EOT
    One Client VPN endpoint per audience, keyed by a short name such as "platform".
      client_cidr            Address range given to clients. Must not overlap the VPC or any destination, and must be /22 to /12.
      saml_provider_arn      IAM SAML provider of this audience's identity provider app.
      portal_saml_provider_arn  IAM SAML provider of the self-service portal app, or null to turn the portal off.
      split_tunnel           true: only the listed networks go through the VPN. false: all traffic does, through a 0.0.0.0/0 route.
      session_timeout_hours  8, 10, 12 or 24. After this the user signs in again, with MFA.
      destinations           CIDRs reachable besides the VPC's own, e.g. a peered VPC.
      egress                 Protocols and ports the endpoint may send to those networks (security group egress).
      saml_group_id          Identity provider group ID allowed to use the endpoint, or null to allow every signed-in user.
      dns_servers            DNS servers for clients. null uses the VPC resolver (VPC CIDR base + 2), so private zones resolve.
  EOT
  type = map(object({
    client_cidr              = string
    saml_provider_arn        = string
    portal_saml_provider_arn = optional(string)
    split_tunnel             = optional(bool, true)
    session_timeout_hours    = optional(number, 8)
    destinations             = optional(list(string), [])
    egress = optional(list(object({
      protocol  = string
      from_port = number
      to_port   = number
      })), [
      { protocol = "tcp", from_port = 443, to_port = 443 },
      { protocol = "tcp", from_port = 53, to_port = 53 },
      { protocol = "udp", from_port = 53, to_port = 53 },
    ])
    saml_group_id = optional(string)
    dns_servers   = optional(list(string))
  }))

  validation {
    condition     = alltrue([for a in values(var.audiences) : contains([8, 10, 12, 24], a.session_timeout_hours)])
    error_message = "session_timeout_hours must be 8, 10, 12 or 24."
  }

  validation {
    condition = alltrue([
      for a in values(var.audiences) :
      can(cidrhost(a.client_cidr, 0)) && tonumber(split("/", a.client_cidr)[1]) >= 12 && tonumber(split("/", a.client_cidr)[1]) <= 22
    ])
    error_message = "client_cidr must be a CIDR block between /12 and /22."
  }

  validation {
    condition     = length(distinct([for a in values(var.audiences) : a.client_cidr])) == length(var.audiences)
    error_message = "Each audience needs its own client_cidr."
  }
}
