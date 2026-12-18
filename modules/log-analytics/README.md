# log-analytics

A Log Analytics workspace for AKS control plane logs, Container Insights, Defender and resource diagnostics. Only the pay-as-you-go and commitment-tier SKUs are accepted; retention and the optional daily cap are validated.

## Usage

```hcl
module "log_analytics" {
  source = "../../modules/log-analytics"

  name                = "log-akslz-prod"
  location            = "westeurope"
  resource_group_name = "rg-akslz-prod-platform"
  retention_in_days   = 90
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
| [azurerm_log_analytics_workspace.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/log_analytics_workspace) | resource |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| location | Azure region, for example 'westeurope'. | `string` | n/a | yes |
| name | Name of the Log Analytics workspace. | `string` | n/a | yes |
| resource_group_name | Name of the existing resource group for the workspace. | `string` | n/a | yes |
| daily_quota_gb | Daily ingestion cap in GB. -1 means no cap. A cap protects the bill in dev; in prod it can silently drop data, so think before setting it. | `number` | `-1` | no |
| local_authentication_enabled | Allow shared-key ingestion and queries. This stack ingests with managed identity (AMA + DCR), so it can be turned off once nothing else in the tenant writes with workspace keys. | `bool` | `true` | no |
| reservation_capacity_in_gb_per_day | Commitment tier in GB/day. Only used, and then required, when sku is CapacityReservation. | `number` | `null` | no |
| retention_in_days | Interactive retention in days (30-730). | `number` | `30` | no |
| sku | Pricing SKU. PerGB2018 is pay-as-you-go; CapacityReservation needs reservation_capacity_in_gb_per_day. | `string` | `"PerGB2018"` | no |
| tags | Tags applied to the workspace. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| id | Resource ID of the workspace. Pass this to diagnostic settings and AKS add-ons. |
| name | Name of the workspace. |
| workspace_id | Workspace (customer) GUID, used by agents and KQL queries. |
<!-- END_TF_DOCS -->
