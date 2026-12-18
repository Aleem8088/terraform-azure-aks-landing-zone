variable "name" {
  description = "Globally unique Key Vault name."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", var.name)) && !strcontains(var.name, "--")
    error_message = "name must be 3-24 characters, start with a letter, end with a letter or digit, use only letters, digits and single '-'."
  }
}

variable "location" {
  description = "Azure region, for example 'westeurope'."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be the short region name in lower case without spaces, for example 'westeurope'."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group for the vault."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be 1-90 characters."
  }
}

variable "tenant_id" {
  description = "Microsoft Entra tenant ID that authenticates requests to the vault."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.tenant_id))
    error_message = "tenant_id must be a GUID."
  }
}

variable "sku_name" {
  description = "Vault SKU. 'premium' adds HSM-backed keys."
  type        = string
  default     = "standard"

  validation {
    condition     = contains(["standard", "premium"], var.sku_name)
    error_message = "sku_name must be 'standard' or 'premium'."
  }
}

variable "soft_delete_retention_days" {
  description = "Days a deleted vault or object stays recoverable (7-90). Cannot be changed after creation."
  type        = number
  default     = 90

  validation {
    condition     = var.soft_delete_retention_days >= 7 && var.soft_delete_retention_days <= 90 && floor(var.soft_delete_retention_days) == var.soft_delete_retention_days
    error_message = "soft_delete_retention_days must be a whole number between 7 and 90."
  }
}

variable "purge_protection_enabled" {
  description = "Block permanent deletion during the retention period. Once on it cannot be turned off. Turning it off is only sensible for throwaway dev vaults."
  type        = bool
  default     = true
}

variable "public_network_access_enabled" {
  description = "Allow the public endpoint at all. Even when true, the firewall default action is Deny and only allowed_ip_ranges get through."
  type        = bool
  default     = false

  validation {
    condition     = var.public_network_access_enabled || var.private_endpoint != null
    error_message = "With public network access disabled the vault is unreachable unless private_endpoint is set."
  }
}

variable "allowed_ip_ranges" {
  description = "Public IPs or CIDRs allowed through the vault firewall when public access is enabled, for example a CI runner range."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.allowed_ip_ranges : can(cidrnetmask(cidr)) || can(cidrhost("${cidr}/32", 0))])
    error_message = "allowed_ip_ranges must be IPv4 addresses or CIDR blocks."
  }
}

variable "private_endpoint" {
  description = "Create a private endpoint for the vault. private_dns_zone_id is the 'privatelink.vaultcore.azure.net' zone; leave it null if DNS is handled centrally."
  type = object({
    subnet_id           = string
    private_dns_zone_id = optional(string)
  })
  default = null
}

variable "role_assignments" {
  description = "Data-plane role assignments on the vault, keyed by a stable name. Use built-in roles such as 'Key Vault Secrets User' or 'Key Vault Administrator'."
  type = map(object({
    principal_id         = string
    role_definition_name = string
    principal_type       = optional(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for ra in var.role_assignments : startswith(ra.role_definition_name, "Key Vault ")
    ])
    error_message = "Only 'Key Vault *' built-in roles are accepted here, to keep broad roles such as Owner or Contributor out of a secrets store."
  }

  validation {
    condition = alltrue([
      for ra in var.role_assignments : ra.principal_type == null || contains(["User", "Group", "ServicePrincipal"], ra.principal_type)
    ])
    error_message = "principal_type must be User, Group, ServicePrincipal or null."
  }
}

variable "diagnostics" {
  description = "Send vault audit logs and metrics to this Log Analytics workspace."
  type = object({
    log_analytics_workspace_id = string
  })
  default = null
}

variable "tags" {
  description = "Tags applied to every resource in this module."
  type        = map(string)
  default     = {}
}
