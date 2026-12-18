variable "name" {
  description = "Name of the virtual network. Also used to derive NSG, route table and peering names."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}[a-zA-Z0-9_]$", var.name))
    error_message = "name must be 2-64 characters of letters, digits, '.', '_' or '-', start with a letter or digit, and end with a letter, digit or '_'."
  }
}

variable "location" {
  description = "Azure region for the virtual network and its NSGs, for example 'westeurope'."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be the short region name in lower case without spaces, for example 'westeurope'."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group that will hold the network resources."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be 1-90 characters."
  }
}

variable "address_space" {
  description = "IPv4 address space(s) of the virtual network in CIDR notation."
  type        = list(string)

  validation {
    condition     = length(var.address_space) > 0 && alltrue([for cidr in var.address_space : can(cidrnetmask(cidr))])
    error_message = "address_space must contain at least one valid IPv4 CIDR block, for example '10.10.0.0/16'."
  }
}

variable "dns_servers" {
  description = "Custom DNS servers for the virtual network, usually the hub DNS resolver or firewall. Empty list means Azure-provided DNS."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for ip in var.dns_servers : can(cidrhost("${ip}/32", 0))])
    error_message = "dns_servers must be a list of IPv4 addresses."
  }
}

variable "subnets" {
  description = <<-EOT
    Subnets to create, keyed by subnet name. Every subnet gets its own NSG.
    - address_prefix: IPv4 CIDR inside address_space.
    - private_endpoint_network_policies: 'Enabled', 'Disabled', 'NetworkSecurityGroupEnabled' or 'RouteTableEnabled'.
    - default_outbound_access_enabled: Azure default outbound access. Off by default; egress should be explicit.
    - route_through_firewall: associate the egress route table (requires egress_firewall_private_ip).
    - nsg_rules: extra NSG rules on top of the Azure defaults.
  EOT
  type = map(object({
    address_prefix                    = string
    private_endpoint_network_policies = optional(string, "Enabled")
    default_outbound_access_enabled   = optional(bool, false)
    route_through_firewall            = optional(bool, false)
    nsg_rules = optional(list(object({
      name                       = string
      priority                   = number
      direction                  = string
      access                     = string
      protocol                   = string
      source_address_prefix      = string
      source_port_range          = optional(string, "*")
      destination_address_prefix = string
      destination_port_ranges    = list(string)
      description                = optional(string)
    })), [])
  }))

  validation {
    condition     = length(var.subnets) > 0
    error_message = "At least one subnet is required."
  }

  validation {
    condition     = alltrue([for name, _ in var.subnets : can(regex("^[a-zA-Z0-9][a-zA-Z0-9._-]{0,78}[a-zA-Z0-9_]$", name))])
    error_message = "Subnet names must be 2-80 characters of letters, digits, '.', '_' or '-'."
  }

  validation {
    condition     = alltrue([for s in var.subnets : can(cidrnetmask(s.address_prefix))])
    error_message = "Every subnet address_prefix must be a valid IPv4 CIDR block."
  }

  # A subnet is inside a VNet range when its prefix is at least as long and its
  # address, masked to the VNet prefix length, equals the VNet network address.
  validation {
    condition = alltrue([
      for s in var.subnets : anytrue([
        for vnet in var.address_space :
        can(cidrnetmask(s.address_prefix)) && can(cidrnetmask(vnet)) &&
        try(
          tonumber(split("/", s.address_prefix)[1]) >= tonumber(split("/", vnet)[1]) &&
          cidrhost("${split("/", s.address_prefix)[0]}/${split("/", vnet)[1]}", 0) == cidrhost(vnet, 0),
          false
        )
      ])
    ])
    error_message = "Every subnet address_prefix must sit inside one of the address_space ranges."
  }

  validation {
    condition = alltrue(flatten([
      for a_name, a in var.subnets : [
        for b_name, b in var.subnets : a_name == b_name || !try(
          (
            tonumber(split("/", a.address_prefix)[1]) <= tonumber(split("/", b.address_prefix)[1])
            ? cidrhost("${split("/", b.address_prefix)[0]}/${split("/", a.address_prefix)[1]}", 0) == cidrhost(a.address_prefix, 0)
            : cidrhost("${split("/", a.address_prefix)[0]}/${split("/", b.address_prefix)[1]}", 0) == cidrhost(b.address_prefix, 0)
          ),
          false
        )
      ]
    ]))
    error_message = "Subnet address prefixes must not overlap."
  }

  validation {
    condition = alltrue([
      for s in var.subnets : contains(["Enabled", "Disabled", "NetworkSecurityGroupEnabled", "RouteTableEnabled"], s.private_endpoint_network_policies)
    ])
    error_message = "private_endpoint_network_policies must be one of Enabled, Disabled, NetworkSecurityGroupEnabled, RouteTableEnabled."
  }

  validation {
    condition = alltrue(flatten([
      for s in var.subnets : [
        for r in s.nsg_rules :
        r.priority >= 100 && r.priority <= 4096 &&
        contains(["Inbound", "Outbound"], r.direction) &&
        contains(["Allow", "Deny"], r.access) &&
        contains(["Tcp", "Udp", "Icmp", "Esp", "Ah", "*"], r.protocol) &&
        length(r.destination_port_ranges) > 0
      ]
    ]))
    error_message = "NSG rules need priority 100-4096, direction Inbound/Outbound, access Allow/Deny, protocol Tcp/Udp/Icmp/Esp/Ah/* and at least one destination port range."
  }

  validation {
    condition = alltrue([
      for s in var.subnets : length(s.nsg_rules) == length(distinct([for r in s.nsg_rules : "${r.direction}-${r.priority}"]))
    ])
    error_message = "NSG rule priorities must be unique per direction within a subnet."
  }

  # Guard against the most common foot-gun: management ports open to the internet.
  validation {
    condition = alltrue(flatten([
      for s in var.subnets : [
        for r in s.nsg_rules : !(
          r.direction == "Inbound" && r.access == "Allow" &&
          contains(["*", "0.0.0.0/0", "Internet", "Any"], r.source_address_prefix) &&
          length(setintersection(toset(r.destination_port_ranges), toset(["*", "22", "3389"]))) > 0
        )
      ]
    ]))
    error_message = "Inbound Allow rules from the internet to SSH (22), RDP (3389) or all ports are not allowed."
  }

  validation {
    condition     = var.egress_firewall_private_ip != null || alltrue([for s in var.subnets : !s.route_through_firewall])
    error_message = "route_through_firewall needs egress_firewall_private_ip to be set."
  }
}

variable "egress_firewall_private_ip" {
  description = "Private IP of the hub firewall or NVA. When set, a route table sends 0.0.0.0/0 to it for subnets with route_through_firewall = true."
  type        = string
  default     = null

  validation {
    condition     = var.egress_firewall_private_ip == null || can(cidrhost("${var.egress_firewall_private_ip}/32", 0))
    error_message = "egress_firewall_private_ip must be an IPv4 address."
  }
}

variable "hub_peering" {
  description = "Optional peering from this spoke to an existing hub VNet. The hub-to-spoke side is owned by whoever owns the hub."
  type = object({
    remote_virtual_network_id = string
    allow_forwarded_traffic   = optional(bool, true)
    use_remote_gateways       = optional(bool, false)
  })
  default = null

  validation {
    condition = var.hub_peering == null || can(regex(
      "(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Network/virtualNetworks/[^/]+$",
      var.hub_peering.remote_virtual_network_id
    ))
    error_message = "hub_peering.remote_virtual_network_id must be a virtual network resource ID."
  }
}

variable "private_dns_zones" {
  description = "Private DNS zones to create and link to this VNet, for example 'privatelink.azurecr.io'. In a full hub-spoke setup these usually live in the hub; leave empty and pass zone IDs to the other modules instead."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for z in var.private_dns_zones : can(regex("^([a-z0-9-]+\\.)+[a-z]{2,}$", z))])
    error_message = "private_dns_zones must be lower-case DNS zone names, for example 'privatelink.vaultcore.azure.net'."
  }
}

variable "tags" {
  description = "Tags applied to every resource in this module."
  type        = map(string)
  default     = {}
}
