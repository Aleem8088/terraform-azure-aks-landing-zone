output "id" {
  description = "Resource ID of the cluster."
  value       = azurerm_kubernetes_cluster.this.id
}

output "name" {
  description = "Name of the cluster."
  value       = azurerm_kubernetes_cluster.this.name
}

output "oidc_issuer_url" {
  description = "OIDC issuer URL. Use it as the issuer of workload identity federated credentials."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "fqdn" {
  description = "Public API server FQDN (null for private clusters)."
  value       = azurerm_kubernetes_cluster.this.fqdn
}

output "private_fqdn" {
  description = "Private API server FQDN (only resolvable from linked networks)."
  value       = azurerm_kubernetes_cluster.this.private_fqdn
}

output "node_resource_group" {
  description = "Name of the AKS-managed node resource group."
  value       = azurerm_kubernetes_cluster.this.node_resource_group
}

output "user_node_pool_ids" {
  description = "Map of user node pool name to resource ID."
  value       = { for name, pool in azurerm_kubernetes_cluster_node_pool.user : name => pool.id }
}

output "security_posture" {
  description = "The security-relevant settings as applied, read back from the cluster resource. Handy for tests and policy checks."
  value = {
    private_cluster_enabled   = azurerm_kubernetes_cluster.this.private_cluster_enabled
    local_account_disabled    = azurerm_kubernetes_cluster.this.local_account_disabled
    azure_rbac_enabled        = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    workload_identity_enabled = azurerm_kubernetes_cluster.this.workload_identity_enabled
    oidc_issuer_enabled       = azurerm_kubernetes_cluster.this.oidc_issuer_enabled
    network_plugin_mode       = azurerm_kubernetes_cluster.this.network_profile[0].network_plugin_mode
    network_policy            = azurerm_kubernetes_cluster.this.network_profile[0].network_policy
    outbound_type             = azurerm_kubernetes_cluster.this.network_profile[0].outbound_type
    defender_enabled          = length(azurerm_kubernetes_cluster.this.microsoft_defender) > 0
    azure_policy_enabled      = azurerm_kubernetes_cluster.this.azure_policy_enabled
  }
}
