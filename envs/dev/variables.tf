variable "workload" {
  description = "Short workload name used in every resource name."
  type        = string
  default     = "akslz"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,7}$", var.workload))
    error_message = "workload must be 3-8 lower-case alphanumeric characters starting with a letter (it ends up in 24-character Key Vault names)."
  }
}

variable "location" {
  description = "Azure region, for example 'westeurope'."
  type        = string
  default     = "westeurope"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be the short region name in lower case without spaces."
  }
}

variable "address_space" {
  description = "Dev VNet range. Must not overlap the pod CIDR (192.168.0.0/16) or the service CIDR (172.16.0.0/16)."
  type        = string
  default     = "10.10.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.address_space)) && try(tonumber(split("/", var.address_space)[1]) <= 20, false)
    error_message = "address_space must be an IPv4 CIDR of /20 or larger."
  }

  validation {
    condition     = !startswith(var.address_space, "192.168.") && !startswith(var.address_space, "172.16.")
    error_message = "address_space must not overlap the pod CIDR 192.168.0.0/16 or the service CIDR 172.16.0.0/16."
  }
}

variable "kubernetes_version" {
  description = "AKS minor version alias such as '1.34'. null takes the AKS default at creation."
  type        = string
  default     = null
}

variable "admin_group_object_ids" {
  description = "Entra ID groups that become cluster admins (Azure RBAC)."
  type        = list(string)

  validation {
    condition     = length(var.admin_group_object_ids) > 0
    error_message = "At least one admin group is required: local accounts are disabled."
  }
}

variable "api_server_authorized_ip_ranges" {
  description = "Public CIDRs allowed to reach the dev API server, Key Vault and registry (office egress, VPN, CI runners)."
  type        = list(string)

  validation {
    condition     = length(var.api_server_authorized_ip_ranges) > 0
    error_message = "Dev has a public API server, so at least one authorized range is required."
  }

  validation {
    condition = alltrue([
      for cidr in var.api_server_authorized_ip_ranges : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) >= 16, false)
    ])
    error_message = "Each authorized range must be an IPv4 CIDR no larger than /16."
  }
}

variable "workload_identities" {
  description = "Workload identities to create: one managed identity per Kubernetes service account, optionally allowed to read Key Vault secrets."
  type = map(object({
    namespace                = string
    service_account          = string
    key_vault_secrets_reader = optional(bool, false)
  }))
  default = {}

  validation {
    condition     = alltrue([for name, _ in var.workload_identities : can(regex("^[a-z][a-z0-9-]{0,29}$", name))])
    error_message = "workload_identities keys must be 1-30 lower-case letters, digits or '-'."
  }
}

variable "tags" {
  description = "Extra tags merged into the default tag set."
  type        = map(string)
  default     = {}
}
