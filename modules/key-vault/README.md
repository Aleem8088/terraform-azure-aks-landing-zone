# key-vault

Key Vault in RBAC mode (access policies are not an option here), purge protection on by default, firewall default action `Deny`, and public network access off unless you ask for it. Optional private endpoint on the `vault` sub-resource, optional diagnostic setting for the `audit` category group, and data-plane role assignments limited to the `Key Vault *` built-in roles.

## Usage

```hcl
module "key_vault" {
  source = "../../modules/key-vault"

  name                = "kv-akslz-prod-1a2b3c"
  location            = "westeurope"
  resource_group_name = "rg-akslz-prod-platform"
  tenant_id           = data.azurerm_client_config.current.tenant_id

  private_endpoint = {
    subnet_id           = module.network.subnet_ids["snet-private-endpoints"]
    private_dns_zone_id = module.network.private_dns_zone_ids["privatelink.vaultcore.azure.net"]
  }

  diagnostics = { log_analytics_workspace_id = module.log_analytics.id }
}
```

Workload access is usually granted from the identity module (see `envs/*/main.tf`) so each app's access sits next to its federated credential.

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
| [azurerm_key_vault.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault) | resource |
| [azurerm_monitor_diagnostic_setting.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_private_endpoint.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_role_assignment.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| location | Azure region, for example 'westeurope'. | `string` | n/a | yes |
| name | Globally unique Key Vault name. | `string` | n/a | yes |
| resource_group_name | Name of the existing resource group for the vault. | `string` | n/a | yes |
| tenant_id | Microsoft Entra tenant ID that authenticates requests to the vault. | `string` | n/a | yes |
| allowed_ip_ranges | Public IPs or CIDRs allowed through the vault firewall when public access is enabled, for example a CI runner range. | `list(string)` | `[]` | no |
| diagnostics | Send vault audit logs and metrics to this Log Analytics workspace. | <pre>object({<br/>    log_analytics_workspace_id = string<br/>  })</pre> | `null` | no |
| private_endpoint | Create a private endpoint for the vault. private_dns_zone_id is the 'privatelink.vaultcore.azure.net' zone; leave it null if DNS is handled centrally. | <pre>object({<br/>    subnet_id           = string<br/>    private_dns_zone_id = optional(string)<br/>  })</pre> | `null` | no |
| public_network_access_enabled | Allow the public endpoint at all. Even when true, the firewall default action is Deny and only allowed_ip_ranges get through. | `bool` | `false` | no |
| purge_protection_enabled | Block permanent deletion during the retention period. Once on it cannot be turned off. Turning it off is only sensible for throwaway dev vaults. | `bool` | `true` | no |
| role_assignments | Data-plane role assignments on the vault, keyed by a stable name. Use built-in roles such as 'Key Vault Secrets User' or 'Key Vault Administrator'. | <pre>map(object({<br/>    principal_id         = string<br/>    role_definition_name = string<br/>    principal_type       = optional(string)<br/>  }))</pre> | `{}` | no |
| sku_name | Vault SKU. 'premium' adds HSM-backed keys. | `string` | `"standard"` | no |
| soft_delete_retention_days | Days a deleted vault or object stays recoverable (7-90). Cannot be changed after creation. | `number` | `90` | no |
| tags | Tags applied to every resource in this module. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| id | Resource ID of the vault. |
| name | Name of the vault. |
| private_endpoint_ip | Private IP of the vault endpoint, or null when no private endpoint was created. |
| public_network_access_enabled | Whether the public endpoint is enabled, read back from the vault. |
| rbac_authorization_enabled | Always true: the vault uses Azure RBAC, not access policies. |
| vault_uri | Data-plane URI, for example https://kv-name.vault.azure.net/. |
<!-- END_TF_DOCS -->
