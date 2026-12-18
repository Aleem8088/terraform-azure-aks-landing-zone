output "aks_name" {
  description = "Cluster name, for 'az aks get-credentials'."
  value       = module.aks.name
}

output "aks_resource_group" {
  description = "Resource group of the cluster."
  value       = azurerm_resource_group.aks.name
}

output "aks_private_fqdn" {
  description = "Private API server FQDN. Resolvable only from the VNet or networks linked to the AKS private DNS zone."
  value       = module.aks.private_fqdn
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

output "egress_via_firewall" {
  description = "True when node egress is forced through the hub firewall."
  value       = local.use_firewall
}
