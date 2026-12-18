variable "name" {
  description = "Name of the Log Analytics workspace."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{2,61}[a-zA-Z0-9]$", var.name))
    error_message = "name must be 4-63 characters of letters, digits or '-', and must not start or end with '-'."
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
  description = "Name of the existing resource group for the workspace."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be 1-90 characters."
  }
}

variable "sku" {
  description = "Pricing SKU. PerGB2018 is pay-as-you-go; CapacityReservation needs reservation_capacity_in_gb_per_day."
  type        = string
  default     = "PerGB2018"

  validation {
    condition     = contains(["PerGB2018", "CapacityReservation"], var.sku)
    error_message = "sku must be PerGB2018 or CapacityReservation. The other SKUs are legacy."
  }
}

variable "reservation_capacity_in_gb_per_day" {
  description = "Commitment tier in GB/day. Only used, and then required, when sku is CapacityReservation."
  type        = number
  default     = null

  validation {
    condition     = var.reservation_capacity_in_gb_per_day == null || contains([50, 100, 200, 300, 400, 500, 1000, 2000, 5000, 10000, 25000, 50000], var.reservation_capacity_in_gb_per_day)
    error_message = "reservation_capacity_in_gb_per_day must be one of the Azure commitment tiers (50, 100, 200, 300, 400, 500, 1000, 2000, 5000, 10000, 25000, 50000)."
  }

  validation {
    condition     = (var.sku == "CapacityReservation") == (var.reservation_capacity_in_gb_per_day != null)
    error_message = "Set reservation_capacity_in_gb_per_day if and only if sku is CapacityReservation."
  }
}

variable "retention_in_days" {
  description = "Interactive retention in days (30-730)."
  type        = number
  default     = 30

  validation {
    condition     = var.retention_in_days >= 30 && var.retention_in_days <= 730 && floor(var.retention_in_days) == var.retention_in_days
    error_message = "retention_in_days must be a whole number between 30 and 730."
  }
}

variable "daily_quota_gb" {
  description = "Daily ingestion cap in GB. -1 means no cap. A cap protects the bill in dev; in prod it can silently drop data, so think before setting it."
  type        = number
  default     = -1

  validation {
    condition     = var.daily_quota_gb == -1 || var.daily_quota_gb >= 0.023
    error_message = "daily_quota_gb must be -1 (no cap) or at least 0.023 GB."
  }
}

variable "local_authentication_enabled" {
  description = "Allow shared-key ingestion and queries. This stack ingests with managed identity (AMA + DCR), so it can be turned off once nothing else in the tenant writes with workspace keys."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to the workspace."
  type        = map(string)
  default     = {}
}
