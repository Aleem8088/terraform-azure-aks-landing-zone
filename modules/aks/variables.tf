############################
# Identity and placement
############################

variable "name" {
  description = "Name of the AKS cluster."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{0,61}[a-zA-Z0-9]$", var.name))
    error_message = "name must be 2-63 characters of letters, digits, '-' or '_', starting and ending with a letter or digit."
  }
}

variable "location" {
  description = "Azure region, for example 'westeurope'."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be the short region name in lower case without spaces, for example 'westeurope'."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group for the cluster resource."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be 1-90 characters."
  }
}

variable "node_resource_group_name" {
  description = "Name of the AKS-managed node resource group. null lets AKS pick MC_<rg>_<cluster>_<region>. Must not exist beforehand."
  type        = string
  default     = null

  validation {
    condition     = var.node_resource_group_name == null || try(length(var.node_resource_group_name) <= 80, false)
    error_message = "node_resource_group_name must be at most 80 characters."
  }
}

variable "dns_prefix" {
  description = "DNS prefix for the API server FQDN."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,52}[a-zA-Z0-9]$", var.dns_prefix))
    error_message = "dns_prefix must be 2-54 characters of letters, digits or '-', starting and ending with a letter or digit."
  }
}

variable "tenant_id" {
  description = "Microsoft Entra tenant used for cluster authentication."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.tenant_id))
    error_message = "tenant_id must be a GUID."
  }
}

variable "admin_group_object_ids" {
  description = "Entra ID group object IDs that get cluster-admin through Azure RBAC. Local accounts are disabled, so at least one group is required or nobody can log in."
  type        = list(string)

  validation {
    condition     = length(var.admin_group_object_ids) > 0
    error_message = "At least one admin group is required because local accounts are disabled."
  }

  validation {
    condition     = alltrue([for id in var.admin_group_object_ids : can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", id))])
    error_message = "admin_group_object_ids must be GUIDs."
  }
}

variable "control_plane_identity_id" {
  description = "Resource ID of the user-assigned identity for the control plane. It needs Network Contributor on the node subnet and Managed Identity Operator on the kubelet identity."
  type        = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.ManagedIdentity/userAssignedIdentities/[^/]+$", var.control_plane_identity_id))
    error_message = "control_plane_identity_id must be a user-assigned identity resource ID."
  }
}

variable "kubelet_identity" {
  description = "User-assigned identity used by kubelet to pull images. Give it AcrPull on the registry."
  type = object({
    client_id                 = string
    object_id                 = string
    user_assigned_identity_id = string
  })

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.ManagedIdentity/userAssignedIdentities/[^/]+$", var.kubelet_identity.user_assigned_identity_id))
    error_message = "kubelet_identity.user_assigned_identity_id must be a user-assigned identity resource ID."
  }
}

############################
# Version and upgrades
############################

variable "kubernetes_version" {
  description = "Kubernetes minor version alias such as '1.34', or a full patch version. null takes the AKS default at creation."
  type        = string
  default     = null

  validation {
    condition     = var.kubernetes_version == null || can(regex("^1\\.[0-9]{2}(\\.[0-9]{1,2})?$", var.kubernetes_version))
    error_message = "kubernetes_version must look like '1.34' or '1.34.2'."
  }
}

variable "sku_tier" {
  description = "Control plane tier. 'Standard' adds the financially backed uptime SLA and is what I would run in production."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be Free, Standard or Premium."
  }
}

variable "automatic_upgrade_channel" {
  description = "Cluster auto-upgrade channel: 'patch', 'stable', 'rapid', 'node-image' or 'none'."
  type        = string
  default     = "patch"

  validation {
    condition     = contains(["patch", "stable", "rapid", "node-image", "none"], var.automatic_upgrade_channel)
    error_message = "automatic_upgrade_channel must be one of patch, stable, rapid, node-image, none."
  }
}

variable "node_os_upgrade_channel" {
  description = "Node OS image upgrade channel: 'NodeImage', 'SecurityPatch', 'Unmanaged' or 'None'."
  type        = string
  default     = "NodeImage"

  validation {
    condition     = contains(["NodeImage", "SecurityPatch", "Unmanaged", "None"], var.node_os_upgrade_channel)
    error_message = "node_os_upgrade_channel must be one of NodeImage, SecurityPatch, Unmanaged, None."
  }

  validation {
    condition     = var.automatic_upgrade_channel != "node-image" || var.node_os_upgrade_channel == "NodeImage"
    error_message = "node_os_upgrade_channel must be NodeImage when automatic_upgrade_channel is node-image."
  }
}

variable "maintenance_windows" {
  description = <<-EOT
    Planned maintenance windows. auto_upgrade governs Kubernetes version upgrades,
    node_os governs node image/security patching. Times are HH:mm in utc_offset.
  EOT
  type = object({
    auto_upgrade = optional(object({
      frequency   = optional(string, "Weekly")
      interval    = optional(number, 1)
      duration    = optional(number, 4)
      day_of_week = optional(string, "Sunday")
      start_time  = optional(string, "02:00")
      utc_offset  = optional(string, "+00:00")
    }), {})
    node_os = optional(object({
      frequency   = optional(string, "Weekly")
      interval    = optional(number, 1)
      duration    = optional(number, 4)
      day_of_week = optional(string, "Saturday")
      start_time  = optional(string, "02:00")
      utc_offset  = optional(string, "+00:00")
    }), {})
  })
  default = {}

  validation {
    condition = alltrue([
      for w in [var.maintenance_windows.auto_upgrade, var.maintenance_windows.node_os] :
      contains(["Daily", "Weekly"], w.frequency)
    ])
    error_message = "This module supports Daily and Weekly maintenance windows."
  }

  validation {
    condition = alltrue([
      for w in [var.maintenance_windows.auto_upgrade, var.maintenance_windows.node_os] :
      w.duration >= 4 && w.duration <= 24 && w.interval >= 1 && w.interval <= 4
    ])
    error_message = "Maintenance window duration must be 4-24 hours and interval 1-4."
  }

  validation {
    condition = alltrue([
      for w in [var.maintenance_windows.auto_upgrade, var.maintenance_windows.node_os] :
      can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]$", w.start_time)) && can(regex("^[+-](0[0-9]|1[0-4]):[0-5][0-9]$", w.utc_offset))
    ])
    error_message = "start_time must be HH:mm (24h) and utc_offset must look like '+05:30' or '-08:00'."
  }

  validation {
    condition = alltrue([
      for w in [var.maintenance_windows.auto_upgrade, var.maintenance_windows.node_os] :
      contains(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"], w.day_of_week)
    ])
    error_message = "day_of_week must be a full English day name, for example 'Sunday'."
  }
}

############################
# Networking
############################

variable "vnet_subnet_id" {
  description = "Subnet for the system pool and, unless overridden per pool, the user pools."
  type        = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.vnet_subnet_id))
    error_message = "vnet_subnet_id must be a subnet resource ID."
  }
}

variable "network_policy" {
  description = "Network policy engine. 'cilium' also switches the data plane to Azure CNI Powered by Cilium."
  type        = string
  default     = "cilium"

  validation {
    condition     = contains(["cilium", "azure", "calico"], var.network_policy)
    error_message = "network_policy must be cilium, azure or calico."
  }
}

variable "pod_cidr" {
  description = "Overlay pod CIDR. Pods do not consume VNet IPs with CNI Overlay, but this range must not overlap the VNet, peered networks or on-prem."
  type        = string
  default     = "192.168.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.pod_cidr))
    error_message = "pod_cidr must be an IPv4 CIDR block."
  }
}

variable "service_cidr" {
  description = "Kubernetes service CIDR. Must not overlap pod_cidr, the VNet or anything routed to it."
  type        = string
  default     = "172.16.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.service_cidr)) && try(tonumber(split("/", var.service_cidr)[1]) >= 12, false)
    error_message = "service_cidr must be an IPv4 CIDR block no larger than /12."
  }

  validation {
    condition = !try(
      (
        tonumber(split("/", var.service_cidr)[1]) <= tonumber(split("/", var.pod_cidr)[1])
        ? cidrhost("${split("/", var.pod_cidr)[0]}/${split("/", var.service_cidr)[1]}", 0) == cidrhost(var.service_cidr, 0)
        : cidrhost("${split("/", var.service_cidr)[0]}/${split("/", var.pod_cidr)[1]}", 0) == cidrhost(var.pod_cidr, 0)
      ),
      false
    )
    error_message = "service_cidr and pod_cidr must not overlap."
  }
}

variable "dns_service_ip" {
  description = "ClusterIP for CoreDNS. Must be inside service_cidr and not its first address."
  type        = string
  default     = "172.16.0.10"

  validation {
    condition = try(
      cidrhost("${var.dns_service_ip}/${split("/", var.service_cidr)[1]}", 0) == cidrhost(var.service_cidr, 0) &&
      var.dns_service_ip != cidrhost(var.service_cidr, 0),
      false
    )
    error_message = "dns_service_ip must be an address inside service_cidr, excluding the network address."
  }
}

variable "outbound_type" {
  description = "Egress path. 'userDefinedRouting' expects the node subnet to have a 0.0.0.0/0 route to a firewall (see the network module)."
  type        = string
  default     = "loadBalancer"

  validation {
    condition     = contains(["loadBalancer", "userDefinedRouting", "managedNATGateway", "userAssignedNATGateway"], var.outbound_type)
    error_message = "outbound_type must be loadBalancer, userDefinedRouting, managedNATGateway or userAssignedNATGateway."
  }
}

variable "private_cluster_enabled" {
  description = "Expose the API server only on a private IP in the VNet. You then need line of sight (hub VPN, jump host, or 'az aks command invoke')."
  type        = bool
  default     = true
}

variable "private_dns_zone_id" {
  description = "For private clusters: 'System' (AKS-managed zone), 'None', or the ID of a 'privatelink.<region>.azmk8s.io' zone. A BYO zone needs Private DNS Zone Contributor for the control plane identity."
  type        = string
  default     = "System"

  validation {
    condition = contains(["System", "None"], var.private_dns_zone_id) || can(regex(
      "(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Network/privateDnsZones/(privatelink|[a-z0-9-]+\\.privatelink)\\.[a-z0-9]+\\.azmk8s\\.io$",
      var.private_dns_zone_id
    ))
    error_message = "private_dns_zone_id must be 'System', 'None' or a private DNS zone ID named privatelink.<region>.azmk8s.io."
  }
}

variable "api_server_authorized_ip_ranges" {
  description = "CIDRs allowed to reach a public API server. Required when the cluster is public, not allowed when it is private."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.api_server_authorized_ip_ranges : can(cidrnetmask(cidr))])
    error_message = "api_server_authorized_ip_ranges must be IPv4 CIDR blocks."
  }

  validation {
    condition     = var.private_cluster_enabled || length(var.api_server_authorized_ip_ranges) > 0
    error_message = "A public API server must be restricted with api_server_authorized_ip_ranges."
  }

  validation {
    condition     = !var.private_cluster_enabled || length(var.api_server_authorized_ip_ranges) == 0
    error_message = "api_server_authorized_ip_ranges does not apply to private clusters; leave it empty."
  }

  validation {
    condition     = !contains(var.api_server_authorized_ip_ranges, "0.0.0.0/0")
    error_message = "0.0.0.0/0 defeats the purpose of authorized IP ranges."
  }
}

############################
# Node pools
############################

variable "system_node_pool" {
  description = "System node pool. It is tainted CriticalAddonsOnly so only system pods land on it."
  type = object({
    name            = optional(string, "system")
    vm_size         = optional(string, "Standard_D4ds_v5")
    min_count       = optional(number, 3)
    max_count       = optional(number, 5)
    zones           = optional(list(string), ["1", "2", "3"])
    max_pods        = optional(number, 110)
    os_sku          = optional(string, "AzureLinux")
    os_disk_type    = optional(string, "Ephemeral")
    os_disk_size_gb = optional(number, 64)
    max_surge       = optional(string, "33%")
  })
  default = {}

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{0,11}$", var.system_node_pool.name))
    error_message = "system_node_pool.name must be 1-12 lower-case alphanumeric characters starting with a letter."
  }

  validation {
    condition     = var.system_node_pool.min_count >= 1 && var.system_node_pool.min_count <= var.system_node_pool.max_count && var.system_node_pool.max_count <= 1000
    error_message = "system_node_pool needs 1 <= min_count <= max_count <= 1000."
  }

  validation {
    condition     = alltrue([for z in var.system_node_pool.zones : contains(["1", "2", "3"], z)])
    error_message = "system_node_pool.zones may only contain '1', '2' and '3'."
  }

  validation {
    condition     = var.system_node_pool.max_pods >= 50 && var.system_node_pool.max_pods <= 250
    error_message = "system_node_pool.max_pods must be between 50 and 250. Below 50, system pods and DaemonSets crowd out everything else."
  }

  validation {
    condition     = contains(["AzureLinux", "Ubuntu", "Ubuntu2204", "Ubuntu2404"], var.system_node_pool.os_sku) && contains(["Ephemeral", "Managed"], var.system_node_pool.os_disk_type)
    error_message = "system_node_pool.os_sku must be a Linux SKU and os_disk_type must be Ephemeral or Managed."
  }

  validation {
    condition     = can(regex("^([1-9][0-9]?|100)%$|^[1-9][0-9]*$", var.system_node_pool.max_surge))
    error_message = "system_node_pool.max_surge must be a node count like '1' or a percentage like '33%'."
  }
}

variable "user_node_pools" {
  description = <<-EOT
    User node pools keyed by pool name (lower-case, max 12 chars). Autoscaling is always on.
    Spot pools get the standard spot taint added automatically.
  EOT
  type = map(object({
    vm_size         = string
    min_count       = number
    max_count       = number
    zones           = optional(list(string), ["1", "2", "3"])
    max_pods        = optional(number, 110)
    os_sku          = optional(string, "AzureLinux")
    os_disk_type    = optional(string, "Ephemeral")
    os_disk_size_gb = optional(number, 64)
    vnet_subnet_id  = optional(string)
    node_labels     = optional(map(string), {})
    node_taints     = optional(list(string), [])
    priority        = optional(string, "Regular")
    spot_max_price  = optional(number, -1)
    max_surge       = optional(string, "33%")
  }))
  default = {}

  validation {
    condition     = alltrue([for name, _ in var.user_node_pools : can(regex("^[a-z][a-z0-9]{0,11}$", name))])
    error_message = "User node pool names must be 1-12 lower-case alphanumeric characters starting with a letter."
  }

  validation {
    condition     = alltrue([for p in var.user_node_pools : p.min_count >= 0 && p.min_count <= p.max_count && p.max_count <= 1000 && p.max_count >= 1])
    error_message = "User node pools need 0 <= min_count <= max_count <= 1000 and max_count >= 1."
  }

  validation {
    condition     = alltrue([for p in var.user_node_pools : p.max_pods >= 50 && p.max_pods <= 250])
    error_message = "User node pool max_pods must be between 50 and 250."
  }

  validation {
    condition     = alltrue([for p in var.user_node_pools : contains(["Regular", "Spot"], p.priority)])
    error_message = "priority must be Regular or Spot."
  }

  validation {
    condition     = alltrue([for p in var.user_node_pools : alltrue([for z in p.zones : contains(["1", "2", "3"], z)])])
    error_message = "zones may only contain '1', '2' and '3'."
  }

  validation {
    condition = alltrue([
      for p in var.user_node_pools : alltrue([
        for t in p.node_taints : can(regex("^[a-zA-Z0-9./-]+=[a-zA-Z0-9._-]*:(NoSchedule|PreferNoSchedule|NoExecute)$", t))
      ])
    ])
    error_message = "node_taints must look like 'key=value:NoSchedule' (or PreferNoSchedule / NoExecute)."
  }

  validation {
    condition     = alltrue([for p in var.user_node_pools : p.vnet_subnet_id == null || can(regex("(?i)/subnets/[^/]+$", p.vnet_subnet_id))])
    error_message = "vnet_subnet_id must be a subnet resource ID."
  }

  validation {
    condition     = !contains(keys(var.user_node_pools), var.system_node_pool.name)
    error_message = "A user node pool cannot reuse the system node pool name."
  }
}

variable "host_encryption_enabled" {
  description = "Encrypt temp disks (including ephemeral OS disks) and disk caches at the host. Needs the Microsoft.Compute/EncryptionAtHost feature registered on the subscription once: az feature register --namespace Microsoft.Compute --name EncryptionAtHost."
  type        = bool
  default     = true
}

variable "auto_scaler_profile" {
  description = "Cluster autoscaler tuning shared by all pools."
  type = object({
    balance_similar_node_groups      = optional(bool, true)
    expander                         = optional(string, "least-waste")
    max_graceful_termination_sec     = optional(number, 600)
    scale_down_delay_after_add       = optional(string, "10m")
    scale_down_unneeded              = optional(string, "10m")
    scale_down_utilization_threshold = optional(number, 0.5)
    skip_nodes_with_local_storage    = optional(bool, false)
    skip_nodes_with_system_pods      = optional(bool, true)
  })
  default = {}

  validation {
    condition     = contains(["least-waste", "most-pods", "priority", "random"], var.auto_scaler_profile.expander)
    error_message = "expander must be least-waste, most-pods, priority or random."
  }

  validation {
    condition     = var.auto_scaler_profile.scale_down_utilization_threshold > 0 && var.auto_scaler_profile.scale_down_utilization_threshold <= 1
    error_message = "scale_down_utilization_threshold must be in (0, 1]."
  }

  validation {
    condition = alltrue([
      for d in [var.auto_scaler_profile.scale_down_delay_after_add, var.auto_scaler_profile.scale_down_unneeded] : can(regex("^[0-9]+[smh]$", d))
    ])
    error_message = "Autoscaler durations must look like '10m', '30s' or '1h'."
  }
}

############################
# Add-ons and observability
############################

variable "log_analytics_workspace_id" {
  description = "Log Analytics workspace for control plane logs, Container Insights and Defender. Required when any of those are enabled."
  type        = string
  default     = null

  validation {
    condition = var.log_analytics_workspace_id != null || !(
      var.container_insights_enabled || var.defender_enabled || length(var.control_plane_log_categories) > 0
    )
    error_message = "log_analytics_workspace_id is required when Container Insights, Defender or control plane logs are enabled."
  }

  validation {
    condition     = var.log_analytics_workspace_id == null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.OperationalInsights/workspaces/[^/]+$", var.log_analytics_workspace_id))
    error_message = "log_analytics_workspace_id must be a Log Analytics workspace resource ID."
  }
}

variable "control_plane_log_categories" {
  description = "AKS resource log categories to send to Log Analytics. Empty list disables the diagnostic setting. kube-audit is large; kube-audit-admin skips read-only calls."
  type        = list(string)
  default     = ["kube-apiserver", "kube-audit-admin", "kube-controller-manager", "kube-scheduler", "cluster-autoscaler", "guard"]

  validation {
    condition = alltrue([
      for c in var.control_plane_log_categories : contains([
        "kube-apiserver", "kube-audit", "kube-audit-admin", "kube-controller-manager",
        "kube-scheduler", "cluster-autoscaler", "cloud-controller-manager", "guard", "csi-azuredisk-controller",
        "csi-azurefile-controller", "csi-snapshot-controller", "fleet-member-agent", "fleet-member-net-controller-manager",
        "fleet-mcs-controller-manager"
      ], c)
    ])
    error_message = "control_plane_log_categories contains an unknown AKS log category."
  }
}

variable "container_insights_enabled" {
  description = "Enable Container Insights (Azure Monitor Agent with managed identity auth) plus its data collection rule."
  type        = bool
  default     = true
}

variable "defender_enabled" {
  description = "Enable the Microsoft Defender for Containers sensor. The Defender plan itself is billed per vCore at subscription level."
  type        = bool
  default     = false
}

variable "azure_policy_enabled" {
  description = "Enable the Azure Policy add-on (Gatekeeper) so policy assignments on the subscription are enforced in-cluster."
  type        = bool
  default     = true
}

variable "key_vault_secrets_provider_enabled" {
  description = "Enable the Secrets Store CSI driver with the Azure Key Vault provider (rotation every 2 minutes)."
  type        = bool
  default     = true
}

variable "image_cleaner_enabled" {
  description = "Enable Image Cleaner (Eraser) to remove unused, vulnerable images from nodes."
  type        = bool
  default     = true
}

variable "run_command_enabled" {
  description = "Allow 'az aks command invoke'. Useful break-glass access to private clusters; it still goes through Azure RBAC."
  type        = bool
  default     = true
}

variable "keda_enabled" {
  description = "Enable the managed KEDA add-on for event-driven pod autoscaling."
  type        = bool
  default     = false
}

variable "vertical_pod_autoscaler_enabled" {
  description = "Enable the managed Vertical Pod Autoscaler add-on."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to the cluster, node pools and monitoring resources."
  type        = map(string)
  default     = {}
}
