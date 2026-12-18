# container-registry

Azure Container Registry with the admin user and anonymous pull always off. Defaults to Premium with public access disabled, zone redundancy, dedicated data endpoints and a 7-day purge of untagged manifests. With `private_endpoint` set it creates a private endpoint on the `registry` sub-resource and, if you pass a zone ID, the DNS zone group.

Validation rejects combinations Azure would reject later (private endpoint, network rules, zone redundancy or retention on a non-Premium SKU) and the one Azure would happily accept but which leaves you with an unreachable registry: public access off with no private endpoint.

When public access is off, `export_policy_enabled` is also off so images cannot be copied out through an export pipeline.

## Usage

```hcl
module "acr" {
  source = "../../modules/container-registry"

  name                = "acrakslzprod1a2b3c"
  location            = "westeurope"
  resource_group_name = "rg-akslz-prod-platform"

  private_endpoint = {
    subnet_id           = module.network.subnet_ids["snet-private-endpoints"]
    private_dns_zone_id = module.network.private_dns_zone_ids["privatelink.azurecr.io"]
  }

  diagnostics = { log_analytics_workspace_id = module.log_analytics.id }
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
| [azurerm_container_registry.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/container_registry) | resource |
| [azurerm_monitor_diagnostic_setting.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_private_endpoint.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| location | Azure region, for example 'westeurope'. | `string` | n/a | yes |
| name | Globally unique registry name (becomes <name>.azurecr.io). | `string` | n/a | yes |
| resource_group_name | Name of the existing resource group for the registry. | `string` | n/a | yes |
| allowed_ip_ranges | Public CIDRs allowed through the registry firewall when public access is on (Premium only). Empty list with public access on means open to the internet. | `list(string)` | `[]` | no |
| data_endpoint_enabled | Use dedicated, region-specific data endpoints so firewall rules can allow <name>.<region>.data.azurecr.io instead of *.blob.core.windows.net (Premium only). | `bool` | `true` | no |
| diagnostics | Send registry logs (login and repository events) and metrics to this Log Analytics workspace. Wrapped in an object so the count stays known at plan time even when the ID is not. | <pre>object({<br/>    log_analytics_workspace_id = string<br/>  })</pre> | `null` | no |
| georeplication_locations | Extra regions to replicate the registry to (Premium only). Each replica is billed like another Premium registry. | <pre>list(object({<br/>    location                = string<br/>    zone_redundancy_enabled = optional(bool, true)<br/>  }))</pre> | `[]` | no |
| private_endpoint | Create a private endpoint for the registry. private_dns_zone_id is the 'privatelink.azurecr.io' zone; leave it null if DNS is handled by Azure Policy in the hub. | <pre>object({<br/>    subnet_id           = string<br/>    private_dns_zone_id = optional(string)<br/>  })</pre> | `null` | no |
| public_network_access_enabled | Allow access over the public endpoint. Disabling it needs Premium and a private endpoint, otherwise nothing can reach the registry. | `bool` | `false` | no |
| sku | Registry SKU. Private endpoints, network rules, zone redundancy, retention and dedicated data endpoints all need Premium. | `string` | `"Premium"` | no |
| tags | Tags applied to every resource in this module. | `map(string)` | `{}` | no |
| untagged_manifest_retention_days | Delete untagged manifests after this many days (Premium only). null disables the policy. | `number` | `7` | no |
| zone_redundancy_enabled | Spread the registry across availability zones in its home region (Premium only, set at creation). | `bool` | `true` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| id | Resource ID of the registry. Use it as the scope for AcrPull role assignments. |
| login_server | Login server, for example myregistry.azurecr.io. |
| name | Name of the registry. |
| private_endpoint_ip | Private IP of the registry endpoint, or null when no private endpoint was created. |
| public_network_access_enabled | Whether the public endpoint is reachable, read back from the registry. |
<!-- END_TF_DOCS -->
