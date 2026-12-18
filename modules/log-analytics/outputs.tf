output "id" {
  description = "Resource ID of the workspace. Pass this to diagnostic settings and AKS add-ons."
  value       = azurerm_log_analytics_workspace.this.id
}

output "name" {
  description = "Name of the workspace."
  value       = azurerm_log_analytics_workspace.this.name
}

output "workspace_id" {
  description = "Workspace (customer) GUID, used by agents and KQL queries."
  value       = azurerm_log_analytics_workspace.this.workspace_id
}
