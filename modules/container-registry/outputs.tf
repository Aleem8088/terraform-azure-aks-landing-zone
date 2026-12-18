output "id" {
  description = "Resource ID of the registry. Use it as the scope for AcrPull role assignments."
  value       = azurerm_container_registry.this.id
}

output "name" {
  description = "Name of the registry."
  value       = azurerm_container_registry.this.name
}

output "login_server" {
  description = "Login server, for example myregistry.azurecr.io."
  value       = azurerm_container_registry.this.login_server
}

output "public_network_access_enabled" {
  description = "Whether the public endpoint is reachable, read back from the registry."
  value       = azurerm_container_registry.this.public_network_access_enabled
}

output "private_endpoint_ip" {
  description = "Private IP of the registry endpoint, or null when no private endpoint was created."
  value       = try(azurerm_private_endpoint.this[0].private_service_connection[0].private_ip_address, null)
}
