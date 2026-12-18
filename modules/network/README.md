# network

A spoke VNet with one NSG per subnet, optional peering to an existing hub, an optional egress route table that sends `0.0.0.0/0` to a hub firewall, and optional private DNS zones linked to the VNet.

Leave `hub_peering` and `egress_firewall_private_ip` unset and you get a standalone single VNet. Set them and the same module becomes a spoke in a hub-spoke topology. The hub-to-spoke peering is not created here because the hub usually belongs to another team and another state file.

Input validation catches the usual mistakes before Azure does: subnets outside the VNet range, overlapping subnets, duplicate NSG priorities, inbound SSH/RDP/any-port from the internet, and firewall routing without a firewall IP.

## Usage

```hcl
module "network" {
  source = "../../modules/network"

  name                = "vnet-akslz-prod"
  location            = "westeurope"
  resource_group_name = "rg-akslz-prod-network"
  address_space       = ["10.20.0.0/16"]

  subnets = {
    snet-aks-nodes         = { address_prefix = "10.20.0.0/22", route_through_firewall = true }
    snet-private-endpoints = { address_prefix = "10.20.4.0/24" }
  }

  egress_firewall_private_ip = "10.0.1.4"
  hub_peering = {
    remote_virtual_network_id = "/subscriptions/<sub>/resourceGroups/rg-hub/providers/Microsoft.Network/virtualNetworks/vnet-hub"
  }
  private_dns_zones = ["privatelink.azurecr.io", "privatelink.vaultcore.azure.net"]
}
```

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.11.0 |
| azurerm | >= 5.16.0, < 6.0.0 |

### Providers

| Name | Version |
| ---- | ------- |
| azurerm | >= 5.16.0, < 6.0.0 |

### Resources

| Name | Type |
| ---- | ---- |
| [azurerm_network_security_group.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_group) | resource |
| [azurerm_network_security_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_security_rule) | resource |
| [azurerm_private_dns_zone.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_dns_zone) | resource |
| [azurerm_private_dns_zone_virtual_network_link.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_dns_zone_virtual_network_link) | resource |
| [azurerm_route_table.egress](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/route_table) | resource |
| [azurerm_subnet.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet) | resource |
| [azurerm_subnet_network_security_group_association.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet_network_security_group_association) | resource |
| [azurerm_subnet_route_table_association.egress](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/subnet_route_table_association) | resource |
| [azurerm_virtual_network.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_network) | resource |
| [azurerm_virtual_network_peering.to_hub](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_network_peering) | resource |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| address_space | IPv4 address space(s) of the virtual network in CIDR notation. | `list(string)` | n/a | yes |
| location | Azure region for the virtual network and its NSGs, for example 'westeurope'. | `string` | n/a | yes |
| name | Name of the virtual network. Also used to derive NSG, route table and peering names. | `string` | n/a | yes |
| resource_group_name | Name of the existing resource group that will hold the network resources. | `string` | n/a | yes |
| subnets | Subnets to create, keyed by subnet name. Every subnet gets its own NSG.<br/>- address_prefix: IPv4 CIDR inside address_space.<br/>- private_endpoint_network_policies: 'Enabled', 'Disabled', 'NetworkSecurityGroupEnabled' or 'RouteTableEnabled'.<br/>- default_outbound_access_enabled: Azure default outbound access. Off by default; egress should be explicit.<br/>- route_through_firewall: associate the egress route table (requires egress_firewall_private_ip).<br/>- nsg_rules: extra NSG rules on top of the Azure defaults. | <pre>map(object({<br/>    address_prefix                    = string<br/>    private_endpoint_network_policies = optional(string, "Enabled")<br/>    default_outbound_access_enabled   = optional(bool, false)<br/>    route_through_firewall            = optional(bool, false)<br/>    nsg_rules = optional(list(object({<br/>      name                       = string<br/>      priority                   = number<br/>      direction                  = string<br/>      access                     = string<br/>      protocol                   = string<br/>      source_address_prefix      = string<br/>      source_port_range          = optional(string, "*")<br/>      destination_address_prefix = string<br/>      destination_port_ranges    = list(string)<br/>      description                = optional(string)<br/>    })), [])<br/>  }))</pre> | n/a | yes |
| dns_servers | Custom DNS servers for the virtual network, usually the hub DNS resolver or firewall. Empty list means Azure-provided DNS. | `list(string)` | `[]` | no |
| egress_firewall_private_ip | Private IP of the hub firewall or NVA. When set, a route table sends 0.0.0.0/0 to it for subnets with route_through_firewall = true. | `string` | `null` | no |
| hub_peering | Optional peering from this spoke to an existing hub VNet. The hub-to-spoke side is owned by whoever owns the hub. | <pre>object({<br/>    remote_virtual_network_id = string<br/>    allow_forwarded_traffic   = optional(bool, true)<br/>    use_remote_gateways       = optional(bool, false)<br/>  })</pre> | `null` | no |
| private_dns_zones | Private DNS zones to create and link to this VNet, for example 'privatelink.azurecr.io'. In a full hub-spoke setup these usually live in the hub; leave empty and pass zone IDs to the other modules instead. | `set(string)` | `[]` | no |
| tags | Tags applied to every resource in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| firewall_routed_subnet_names | Names of subnets whose default route points at the egress firewall. |
| nsg_ids | Map of subnet name to the ID of the NSG associated with it. |
| private_dns_zone_ids | Map of private DNS zone name to zone resource ID. |
| route_table_id | ID of the egress route table, or null when no firewall IP was given. |
| subnet_ids | Map of subnet name to subnet resource ID. |
| vnet_id | Resource ID of the virtual network. |
| vnet_name | Name of the virtual network. |
<!-- END_TF_DOCS -->
