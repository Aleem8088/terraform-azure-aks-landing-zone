variable "name" {
  description = "Globally unique registry name (becomes <name>.azurecr.io)."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9]{5,50}$", var.name))
    error_message = "name must be 5-50 alphanumeric characters with no dashes."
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
  description = "Name of the existing resource group for the registry."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be 1-90 characters."
  }
}

variable "sku" {
  description = "Registry SKU. Private endpoints, network rules, zone redundancy, retention and dedicated data endpoints all need Premium."
  type        = string
  default     = "Premium"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Basic, Standard or Premium."
  }
}

variable "public_network_access_enabled" {
  description = "Allow access over the public endpoint. Disabling it needs Premium and a private endpoint, otherwise nothing can reach the registry."
  type        = bool
  default     = false

  validation {
    condition     = var.public_network_access_enabled || var.sku == "Premium"
    error_message = "Disabling public network access requires the Premium SKU."
  }

  validation {
    condition     = var.public_network_access_enabled || var.private_endpoint != null
    error_message = "With public network access disabled the registry is unreachable unless private_endpoint is set."
  }
}

variable "allowed_ip_ranges" {
  description = "Public CIDRs allowed through the registry firewall when public access is on (Premium only). Empty list with public access on means open to the internet."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.allowed_ip_ranges : can(cidrnetmask(cidr))])
    error_message = "allowed_ip_ranges must be IPv4 CIDR blocks."
  }

  validation {
    condition     = length(var.allowed_ip_ranges) == 0 || var.sku == "Premium"
    error_message = "IP network rules require the Premium SKU."
  }
}

variable "zone_redundancy_enabled" {
  description = "Spread the registry across availability zones in its home region (Premium only, set at creation)."
  type        = bool
  default     = true

  validation {
    condition     = !var.zone_redundancy_enabled || var.sku == "Premium"
    error_message = "Zone redundancy requires the Premium SKU."
  }
}

variable "untagged_manifest_retention_days" {
  description = "Delete untagged manifests after this many days (Premium only). null disables the policy."
  type        = number
  default     = 7

  validation {
    condition     = var.untagged_manifest_retention_days == null || try(var.untagged_manifest_retention_days >= 0 && var.untagged_manifest_retention_days <= 365, false)
    error_message = "untagged_manifest_retention_days must be between 0 and 365, or null."
  }

  validation {
    condition     = var.untagged_manifest_retention_days == null || var.sku == "Premium"
    error_message = "Retention policies require the Premium SKU. Set untagged_manifest_retention_days = null for Basic or Standard."
  }
}

variable "data_endpoint_enabled" {
  description = "Use dedicated, region-specific data endpoints so firewall rules can allow <name>.<region>.data.azurecr.io instead of *.blob.core.windows.net (Premium only)."
  type        = bool
  default     = true

  validation {
    condition     = !var.data_endpoint_enabled || var.sku == "Premium"
    error_message = "Dedicated data endpoints require the Premium SKU."
  }
}

variable "georeplication_locations" {
  description = "Extra regions to replicate the registry to (Premium only). Each replica is billed like another Premium registry."
  type = list(object({
    location                = string
    zone_redundancy_enabled = optional(bool, true)
  }))
  default = []

  validation {
    condition     = length(var.georeplication_locations) == 0 || var.sku == "Premium"
    error_message = "Geo-replication requires the Premium SKU."
  }

  validation {
    condition     = !contains([for r in var.georeplication_locations : r.location], var.location)
    error_message = "georeplication_locations must not include the registry's home location."
  }
}

variable "private_endpoint" {
  description = "Create a private endpoint for the registry. private_dns_zone_id is the 'privatelink.azurecr.io' zone; leave it null if DNS is handled by Azure Policy in the hub."
  type = object({
    subnet_id           = string
    private_dns_zone_id = optional(string)
  })
  default = null

  validation {
    condition     = var.private_endpoint == null || var.sku == "Premium"
    error_message = "Private endpoints require the Premium SKU."
  }
}

variable "diagnostics" {
  description = "Send registry logs (login and repository events) and metrics to this Log Analytics workspace. Wrapped in an object so the count stays known at plan time even when the ID is not."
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
