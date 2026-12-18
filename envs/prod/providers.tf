# Subscription and tenant come from ARM_SUBSCRIPTION_ID / ARM_TENANT_ID, and
# credentials from OIDC (ARM_USE_OIDC=true in CI) or the Azure CLI locally.
provider "azurerm" {
  storage_use_azuread = true

  # azurerm 5.x registers nothing by default. These are the providers this stack uses.
  resource_providers_to_register = [
    "Microsoft.ContainerRegistry",
    "Microsoft.ContainerService",
    "Microsoft.Insights",
    "Microsoft.KeyVault",
    "Microsoft.ManagedIdentity",
    "Microsoft.Network",
    "Microsoft.OperationalInsights",
    "Microsoft.Security",
  ]

  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }

    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }
}
