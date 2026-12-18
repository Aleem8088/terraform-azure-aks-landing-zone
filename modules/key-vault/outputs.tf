output "id" {
  description = "Resource ID of the vault."
  value       = azurerm_key_vault.this.id
}

output "name" {
  description = "Name of the vault."
  value       = azurerm_key_vault.this.name
}

output "vault_uri" {
  description = "Data-plane URI, for example https://kv-name.vault.azure.net/."
  value       = azurerm_key_vault.this.vault_uri
}

output "rbac_authorization_enabled" {
  description = "Always true: the vault uses Azure RBAC, not access policies."
  value       = azurerm_key_vault.this.rbac_authorization_enabled
}

output "public_network_access_enabled" {
  description = "Whether the public endpoint is enabled, read back from the vault."
  value       = azurerm_key_vault.this.public_network_access_enabled
}

output "private_endpoint_ip" {
  description = "Private IP of the vault endpoint, or null when no private endpoint was created."
  value       = try(azurerm_private_endpoint.this[0].private_service_connection[0].private_ip_address, null)
}
