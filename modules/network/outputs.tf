output "vnet_id" {
  description = "Resource ID of the virtual network."
  value       = azurerm_virtual_network.this.id
}

output "vnet_name" {
  description = "Name of the virtual network."
  value       = azurerm_virtual_network.this.name
}

output "subnet_ids" {
  description = "Map of subnet name to subnet resource ID."
  value       = { for name, subnet in azurerm_subnet.this : name => subnet.id }
}

output "nsg_ids" {
  description = "Map of subnet name to the ID of the NSG associated with it."
  value       = { for name, nsg in azurerm_network_security_group.this : name => nsg.id }
}

output "route_table_id" {
  description = "ID of the egress route table, or null when no firewall IP was given."
  value       = one(azurerm_route_table.egress[*].id)
}

output "firewall_routed_subnet_names" {
  description = "Names of subnets whose default route points at the egress firewall."
  value       = sort(keys(azurerm_subnet_route_table_association.egress))
}

output "private_dns_zone_ids" {
  description = "Map of private DNS zone name to zone resource ID."
  value       = { for name, zone in azurerm_private_dns_zone.this : name => zone.id }
}
