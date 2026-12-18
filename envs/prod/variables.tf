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
  description = "Azure region. Restricted to regions with three availability zones because the node pools are zonal."
  type        = string
  default     = "westeurope"

  validation {
    condition = contains([
      "westeurope", "northeurope", "uksouth", "swedencentral", "germanywestcentral", "francecentral",
      "eastus", "eastus2", "centralus", "westus2", "westus3", "centralindia", "southeastasia", "australiaeast", "japaneast"
    ], var.location)
    error_message = "location must be one of the zone-redundant regions listed in variables.tf."
  }
}

variable "address_space" {
  description = "Spoke VNet range. Must not overlap the hub, other spokes, the pod CIDR (192.168.0.0/16) or the service CIDR (172.16.0.0/16)."
  type        = string
  default     = "10.20.0.0/16"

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
  description = "AKS minor version alias such as '1.34'. Patch upgrades are automatic inside the maintenance window. null takes the AKS default at creation."
  type        = string
  default     = null
}

variable "admin_group_object_ids" {
  description = "Entra ID groups that become cluster admins (Azure RBAC). Use a PIM-enabled group in a real tenant."
  type        = list(string)

  validation {
    condition     = length(var.admin_group_object_ids) > 0
    error_message = "Prod needs at least one admin group: local accounts are disabled."
  }
}

variable "hub_peering" {
  description = "Existing hub VNet to peer with. null runs the spoke standalone."
  type = object({
    remote_virtual_network_id = string
    use_remote_gateways       = optional(bool, false)
  })
  default = null
}

variable "egress_firewall_private_ip" {
  description = "Hub firewall private IP. When set, node egress goes through it (outbound_type = userDefinedRouting)."
  type        = string
  default     = null

  validation {
    condition     = var.egress_firewall_private_ip == null || var.hub_peering != null
    error_message = "Routing egress through a firewall needs hub_peering so the firewall is reachable."
  }
}

variable "dns_servers" {
  description = "Custom DNS servers (for example the hub DNS Private Resolver inbound endpoint). Empty uses Azure DNS."
  type        = list(string)
  default     = []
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
