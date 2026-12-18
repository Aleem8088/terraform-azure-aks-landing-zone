output "aks_name" {
  description = "Cluster name, for 'az aks get-credentials'."
  value       = module.aks.name
}

output "aks_resource_group" {
  description = "Resource group of the cluster."
  value       = azurerm_resource_group.aks.name
}

output "aks_fqdn" {
  description = "Public API server FQDN (reachable only from the authorized ranges)."
  value       = module.aks.fqdn
}

output "aks_oidc_issuer_url" {
  description = "OIDC issuer for additional federated credentials."
  value       = module.aks.oidc_issuer_url
}

output "aks_security_posture" {
  description = "Security-relevant cluster settings read back from the resource."
  value       = module.aks.security_posture
}

output "acr_login_server" {
  description = "Registry login server."
  value       = module.acr.login_server
}

output "key_vault_uri" {
  description = "Key Vault URI for the Secrets Store CSI driver SecretProviderClass."
  value       = module.key_vault.vault_uri
}

output "workload_identity_client_ids" {
  description = "Client IDs to put in each service account's azure.workload.identity/client-id annotation."
  value       = module.workload_identity.client_ids
}
