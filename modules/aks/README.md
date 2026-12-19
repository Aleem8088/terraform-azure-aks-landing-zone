# aks

An AKS cluster with the settings I would want on day one, plus autoscaled user node pools and the monitoring wiring that the Azure CLI normally does for you.

Fixed on purpose (not variables): local accounts disabled, Entra ID with Azure RBAC, OIDC issuer and workload identity on, Azure CNI Overlay, user-assigned control plane and kubelet identities, autoscaling on every pool, no node public IPs, system pool tainted `CriticalAddonsOnly`.

Configurable: private or public API server (public requires authorized IP ranges), Cilium/Azure/Calico network policy, outbound type, upgrade channels and maintenance windows, Container Insights (with its data collection rule), Defender sensor, Azure Policy, Key Vault CSI driver, Image Cleaner, KEDA, VPA, control plane log categories, spot pools.

## Usage

```hcl
module "aks" {
  source = "../../modules/aks"

  name                   = "aks-akslz-prod"
  location               = "westeurope"
  resource_group_name    = "rg-akslz-prod-aks"
  dns_prefix             = "aks-akslz-prod"
  tenant_id              = data.azurerm_client_config.current.tenant_id
  admin_group_object_ids = ["<entra-group-object-id>"]

  control_plane_identity_id = module.cluster_identity.ids["id-cp"]
  kubelet_identity = {
    client_id                 = module.cluster_identity.client_ids["id-kubelet"]
    object_id                 = module.cluster_identity.principal_ids["id-kubelet"]
    user_assigned_identity_id = module.cluster_identity.ids["id-kubelet"]
  }

  vnet_subnet_id             = module.network.subnet_ids["snet-aks-nodes"]
  log_analytics_workspace_id = module.log_analytics.id

  user_node_pools = {
    apps = { vm_size = "Standard_D4ds_v5", min_count = 3, max_count = 12 }
  }
}
```

The control plane identity needs **Network Contributor** on the node subnet and **Managed Identity Operator** on the kubelet identity before the cluster is created; `envs/prod/main.tf` shows the wiring.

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
| [azurerm_kubernetes_cluster.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/kubernetes_cluster) | resource |
| [azurerm_kubernetes_cluster_node_pool.user](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/kubernetes_cluster_node_pool) | resource |
| [azurerm_monitor_data_collection_rule.container_insights](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
| [azurerm_monitor_data_collection_rule_association.container_insights](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule_association) | resource |
| [azurerm_monitor_diagnostic_setting.control_plane](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| admin_group_object_ids | Entra ID group object IDs that get cluster-admin through Azure RBAC. Local accounts are disabled, so at least one group is required or nobody can log in. | `list(string)` | n/a | yes |
| control_plane_identity_id | Resource ID of the user-assigned identity for the control plane. It needs Network Contributor on the node subnet and Managed Identity Operator on the kubelet identity. | `string` | n/a | yes |
| dns_prefix | DNS prefix for the API server FQDN. | `string` | n/a | yes |
| kubelet_identity | User-assigned identity used by kubelet to pull images. Give it AcrPull on the registry. | <pre>object({<br/>    client_id                 = string<br/>    object_id                 = string<br/>    user_assigned_identity_id = string<br/>  })</pre> | n/a | yes |
| location | Azure region, for example 'westeurope'. | `string` | n/a | yes |
| name | Name of the AKS cluster. | `string` | n/a | yes |
| resource_group_name | Name of the existing resource group for the cluster resource. | `string` | n/a | yes |
| tenant_id | Microsoft Entra tenant used for cluster authentication. | `string` | n/a | yes |
| vnet_subnet_id | Subnet for the system pool and, unless overridden per pool, the user pools. | `string` | n/a | yes |
| api_server_authorized_ip_ranges | CIDRs allowed to reach a public API server. Required when the cluster is public, not allowed when it is private. | `list(string)` | `[]` | no |
| auto_scaler_profile | Cluster autoscaler tuning shared by all pools. | <pre>object({<br/>    balance_similar_node_groups      = optional(bool, true)<br/>    expander                         = optional(string, "least-waste")<br/>    max_graceful_termination_sec     = optional(number, 600)<br/>    scale_down_delay_after_add       = optional(string, "10m")<br/>    scale_down_unneeded              = optional(string, "10m")<br/>    scale_down_utilization_threshold = optional(number, 0.5)<br/>    skip_nodes_with_local_storage    = optional(bool, false)<br/>    skip_nodes_with_system_pods      = optional(bool, true)<br/>  })</pre> | `{}` | no |
| automatic_upgrade_channel | Cluster auto-upgrade channel: 'patch', 'stable', 'rapid', 'node-image' or 'none'. | `string` | `"patch"` | no |
| azure_policy_enabled | Enable the Azure Policy add-on (Gatekeeper) so policy assignments on the subscription are enforced in-cluster. | `bool` | `true` | no |
| container_insights_enabled | Enable Container Insights (Azure Monitor Agent with managed identity auth) plus its data collection rule. | `bool` | `true` | no |
| control_plane_log_categories | AKS resource log categories to send to Log Analytics. Empty list disables the diagnostic setting. kube-audit is large; kube-audit-admin skips read-only calls. | `list(string)` | <pre>[<br/>  "kube-apiserver",<br/>  "kube-audit-admin",<br/>  "kube-controller-manager",<br/>  "kube-scheduler",<br/>  "cluster-autoscaler",<br/>  "guard"<br/>]</pre> | no |
| defender_enabled | Enable the Microsoft Defender for Containers sensor. The Defender plan itself is billed per vCore at subscription level. | `bool` | `false` | no |
| dns_service_ip | ClusterIP for CoreDNS. Must be inside service_cidr and not its first address. | `string` | `"172.16.0.10"` | no |
| host_encryption_enabled | Encrypt temp disks (including ephemeral OS disks) and disk caches at the host. Needs the Microsoft.Compute/EncryptionAtHost feature registered on the subscription once: az feature register --namespace Microsoft.Compute --name EncryptionAtHost. | `bool` | `true` | no |
| image_cleaner_enabled | Enable Image Cleaner (Eraser) to remove unused, vulnerable images from nodes. | `bool` | `true` | no |
| keda_enabled | Enable the managed KEDA add-on for event-driven pod autoscaling. | `bool` | `false` | no |
| key_vault_secrets_provider_enabled | Enable the Secrets Store CSI driver with the Azure Key Vault provider (rotation every 2 minutes). | `bool` | `true` | no |
| kubernetes_version | Kubernetes minor version alias such as '1.34', or a full patch version. null takes the AKS default at creation. | `string` | `null` | no |
| log_analytics_workspace_id | Log Analytics workspace for control plane logs, Container Insights and Defender. Required when any of those are enabled. | `string` | `null` | no |
| maintenance_windows | Planned maintenance windows. auto_upgrade governs Kubernetes version upgrades,<br/>node_os governs node image/security patching. Times are HH:mm in utc_offset. | <pre>object({<br/>    auto_upgrade = optional(object({<br/>      frequency   = optional(string, "Weekly")<br/>      interval    = optional(number, 1)<br/>      duration    = optional(number, 4)<br/>      day_of_week = optional(string, "Sunday")<br/>      start_time  = optional(string, "02:00")<br/>      utc_offset  = optional(string, "+00:00")<br/>    }), {})<br/>    node_os = optional(object({<br/>      frequency   = optional(string, "Weekly")<br/>      interval    = optional(number, 1)<br/>      duration    = optional(number, 4)<br/>      day_of_week = optional(string, "Saturday")<br/>      start_time  = optional(string, "02:00")<br/>      utc_offset  = optional(string, "+00:00")<br/>    }), {})<br/>  })</pre> | `{}` | no |
| network_policy | Network policy engine. 'cilium' also switches the data plane to Azure CNI Powered by Cilium. | `string` | `"cilium"` | no |
| node_os_upgrade_channel | Node OS image upgrade channel: 'NodeImage', 'SecurityPatch', 'Unmanaged' or 'None'. | `string` | `"NodeImage"` | no |
| node_resource_group_name | Name of the AKS-managed node resource group. null lets AKS pick MC_<rg>_<cluster>_<region>. Must not exist beforehand. | `string` | `null` | no |
| outbound_type | Egress path. 'userDefinedRouting' expects the node subnet to have a 0.0.0.0/0 route to a firewall (see the network module). | `string` | `"loadBalancer"` | no |
| pod_cidr | Overlay pod CIDR. Pods do not consume VNet IPs with CNI Overlay, but this range must not overlap the VNet, peered networks or on-prem. | `string` | `"192.168.0.0/16"` | no |
| private_cluster_enabled | Expose the API server only on a private IP in the VNet. You then need line of sight (hub VPN, jump host, or 'az aks command invoke'). | `bool` | `true` | no |
| private_dns_zone_id | For private clusters: 'System' (AKS-managed zone), 'None', or the ID of a 'privatelink.<region>.azmk8s.io' zone. A BYO zone needs Private DNS Zone Contributor for the control plane identity. | `string` | `"System"` | no |
| run_command_enabled | Allow 'az aks command invoke'. Useful break-glass access to private clusters; it still goes through Azure RBAC. | `bool` | `true` | no |
| service_cidr | Kubernetes service CIDR. Must not overlap pod_cidr, the VNet or anything routed to it. | `string` | `"172.16.0.0/16"` | no |
| sku_tier | Control plane tier. 'Standard' adds the financially backed uptime SLA and is what I would run in production. | `string` | `"Standard"` | no |
| system_node_pool | System node pool. It is tainted CriticalAddonsOnly so only system pods land on it. | <pre>object({<br/>    name            = optional(string, "system")<br/>    vm_size         = optional(string, "Standard_D4ds_v5")<br/>    min_count       = optional(number, 3)<br/>    max_count       = optional(number, 5)<br/>    zones           = optional(list(string), ["1", "2", "3"])<br/>    max_pods        = optional(number, 110)<br/>    os_sku          = optional(string, "AzureLinux")<br/>    os_disk_type    = optional(string, "Ephemeral")<br/>    os_disk_size_gb = optional(number, 64)<br/>    max_surge       = optional(string, "33%")<br/>  })</pre> | `{}` | no |
| tags | Tags applied to the cluster, node pools and monitoring resources. | `map(string)` | `{}` | no |
| user_node_pools | User node pools keyed by pool name (lower-case, max 12 chars). Autoscaling is always on.<br/>Spot pools get the standard spot taint added automatically. | <pre>map(object({<br/>    vm_size         = string<br/>    min_count       = number<br/>    max_count       = number<br/>    zones           = optional(list(string), ["1", "2", "3"])<br/>    max_pods        = optional(number, 110)<br/>    os_sku          = optional(string, "AzureLinux")<br/>    os_disk_type    = optional(string, "Ephemeral")<br/>    os_disk_size_gb = optional(number, 64)<br/>    vnet_subnet_id  = optional(string)<br/>    node_labels     = optional(map(string), {})<br/>    node_taints     = optional(list(string), [])<br/>    priority        = optional(string, "Regular")<br/>    spot_max_price  = optional(number, -1)<br/>    max_surge       = optional(string, "33%")<br/>  }))</pre> | `{}` | no |
| vertical_pod_autoscaler_enabled | Enable the managed Vertical Pod Autoscaler add-on. | `bool` | `false` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| fqdn | Public API server FQDN (null for private clusters). |
| id | Resource ID of the cluster. |
| name | Name of the cluster. |
| node_resource_group | Name of the AKS-managed node resource group. |
| oidc_issuer_url | OIDC issuer URL. Use it as the issuer of workload identity federated credentials. |
| private_fqdn | Private API server FQDN (only resolvable from linked networks). |
| security_posture | The security-relevant settings as applied, read back from the cluster resource. Handy for tests and policy checks. |
| user_node_pool_ids | Map of user node pool name to resource ID. |
<!-- END_TF_DOCS -->
