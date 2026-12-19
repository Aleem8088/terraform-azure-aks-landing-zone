locals {
  # Cilium network policy only works with the Cilium data plane, and the other
  # engines only with the Azure data plane, so one input drives both.
  network_data_plane = var.network_policy == "cilium" ? "cilium" : "azure"

  spot_taint = "kubernetes.azure.com/scalesetpriority=spot:NoSchedule"

  user_node_pools = {
    for name, pool in var.user_node_pools : name => merge(pool, {
      node_taints = pool.priority == "Spot" ? distinct(concat(pool.node_taints, [local.spot_taint])) : pool.node_taints
    })
  }

  monitoring_needed = var.container_insights_enabled || var.defender_enabled || length(var.control_plane_log_categories) > 0
}

resource "azurerm_kubernetes_cluster" "this" {
  #checkov:skip=CKV_AZURE_168:max_pods comes from var.system_node_pool, whose validation enforces 50-250 (default 110); checkov cannot resolve object attributes.
  #checkov:skip=CKV_AZURE_117:Customer-managed disk keys need a Disk Encryption Set plus Key Vault key rotation, which this stack does not own. OS disks are ephemeral and host encryption is on by default.
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  node_resource_group = var.node_resource_group_name
  dns_prefix          = var.dns_prefix
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.sku_tier
  tags                = var.tags

  automatic_upgrade_channel = var.automatic_upgrade_channel == "none" ? null : var.automatic_upgrade_channel
  node_os_upgrade_channel   = var.node_os_upgrade_channel

  # Identity: Entra ID only. No static kubeconfig credentials exist for this cluster.
  local_account_disabled            = true
  role_based_access_control_enabled = true
  oidc_issuer_enabled               = true
  workload_identity_enabled         = true

  azure_active_directory_role_based_access_control {
    tenant_id              = var.tenant_id
    azure_rbac_enabled     = true
    admin_group_object_ids = var.admin_group_object_ids
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [var.control_plane_identity_id]
  }

  kubelet_identity {
    client_id                 = var.kubelet_identity.client_id
    object_id                 = var.kubelet_identity.object_id
    user_assigned_identity_id = var.kubelet_identity.user_assigned_identity_id
  }

  # API server exposure
  private_cluster_enabled             = var.private_cluster_enabled
  private_dns_zone_id                 = var.private_cluster_enabled ? var.private_dns_zone_id : null
  private_cluster_public_fqdn_enabled = false
  run_command_enabled                 = var.run_command_enabled

  dynamic "api_server_access_profile" {
    for_each = var.private_cluster_enabled ? [] : [1]

    content {
      authorized_ip_ranges = var.api_server_authorized_ip_ranges
    }
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = local.network_data_plane
    network_policy      = var.network_policy
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = var.dns_service_ip
    outbound_type       = var.outbound_type
    load_balancer_sku   = "standard"
  }

  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name                         = var.system_node_pool.name
    temporary_name_for_rotation  = "${substr(var.system_node_pool.name, 0, 8)}tmp"
    vm_size                      = var.system_node_pool.vm_size
    vnet_subnet_id               = var.vnet_subnet_id
    zones                        = var.system_node_pool.zones
    auto_scaling_enabled         = true
    min_count                    = var.system_node_pool.min_count
    max_count                    = var.system_node_pool.max_count
    node_count                   = var.system_node_pool.min_count
    max_pods                     = var.system_node_pool.max_pods
    os_sku                       = var.system_node_pool.os_sku
    os_disk_type                 = var.system_node_pool.os_disk_type
    os_disk_size_gb              = var.system_node_pool.os_disk_size_gb
    only_critical_addons_enabled = true
    host_encryption_enabled      = var.host_encryption_enabled
    node_public_ip_enabled       = false
    tags                         = var.tags

    upgrade_settings {
      max_surge                     = var.system_node_pool.max_surge
      drain_timeout_in_minutes      = 30
      node_soak_duration_in_minutes = 0
    }
  }

  auto_scaler_profile {
    balance_similar_node_groups      = var.auto_scaler_profile.balance_similar_node_groups
    expander                         = var.auto_scaler_profile.expander
    max_graceful_termination_sec     = var.auto_scaler_profile.max_graceful_termination_sec
    scale_down_delay_after_add       = var.auto_scaler_profile.scale_down_delay_after_add
    scale_down_unneeded              = var.auto_scaler_profile.scale_down_unneeded
    scale_down_utilization_threshold = var.auto_scaler_profile.scale_down_utilization_threshold
    skip_nodes_with_local_storage    = var.auto_scaler_profile.skip_nodes_with_local_storage
    skip_nodes_with_system_pods      = var.auto_scaler_profile.skip_nodes_with_system_pods
  }

  maintenance_window_auto_upgrade {
    frequency   = var.maintenance_windows.auto_upgrade.frequency
    interval    = var.maintenance_windows.auto_upgrade.interval
    duration    = var.maintenance_windows.auto_upgrade.duration
    day_of_week = var.maintenance_windows.auto_upgrade.frequency == "Weekly" ? var.maintenance_windows.auto_upgrade.day_of_week : null
    start_time  = var.maintenance_windows.auto_upgrade.start_time
    utc_offset  = var.maintenance_windows.auto_upgrade.utc_offset
  }

  maintenance_window_node_os {
    frequency   = var.maintenance_windows.node_os.frequency
    interval    = var.maintenance_windows.node_os.interval
    duration    = var.maintenance_windows.node_os.duration
    day_of_week = var.maintenance_windows.node_os.frequency == "Weekly" ? var.maintenance_windows.node_os.day_of_week : null
    start_time  = var.maintenance_windows.node_os.start_time
    utc_offset  = var.maintenance_windows.node_os.utc_offset
  }

  # Add-ons
  azure_policy_enabled         = var.azure_policy_enabled
  image_cleaner_enabled        = var.image_cleaner_enabled
  image_cleaner_interval_hours = var.image_cleaner_enabled ? 48 : null

  dynamic "key_vault_secrets_provider" {
    for_each = var.key_vault_secrets_provider_enabled ? [1] : []

    content {
      secret_rotation_enabled  = true
      secret_rotation_interval = "2m"
    }
  }

  dynamic "oms_agent" {
    for_each = var.container_insights_enabled ? [1] : []

    content {
      log_analytics_workspace_id      = var.log_analytics_workspace_id
      msi_auth_for_monitoring_enabled = true
    }
  }

  dynamic "microsoft_defender" {
    for_each = var.defender_enabled ? [1] : []

    content {
      log_analytics_workspace_id = var.log_analytics_workspace_id
    }
  }

  dynamic "workload_autoscaler_profile" {
    for_each = var.keda_enabled || var.vertical_pod_autoscaler_enabled ? [1] : []

    content {
      keda_enabled                    = var.keda_enabled
      vertical_pod_autoscaler_enabled = var.vertical_pod_autoscaler_enabled
    }
  }

  lifecycle {
    # The autoscaler owns node counts after creation.
    ignore_changes = [default_node_pool[0].node_count]

    precondition {
      condition     = !local.monitoring_needed || var.log_analytics_workspace_id != null
      error_message = "log_analytics_workspace_id is required when Container Insights, Defender or control plane logs are enabled."
    }
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "user" {
  #checkov:skip=CKV_AZURE_168:max_pods comes from var.user_node_pools, whose validation enforces 50-250 (default 110); checkov cannot resolve map-of-object attributes.
  for_each = local.user_node_pools

  name                    = each.key
  kubernetes_cluster_id   = azurerm_kubernetes_cluster.this.id
  mode                    = "User"
  vm_size                 = each.value.vm_size
  vnet_subnet_id          = coalesce(each.value.vnet_subnet_id, var.vnet_subnet_id)
  zones                   = each.value.zones
  orchestrator_version    = var.kubernetes_version
  auto_scaling_enabled    = true
  min_count               = each.value.min_count
  max_count               = each.value.max_count
  node_count              = each.value.min_count
  max_pods                = each.value.max_pods
  os_type                 = "Linux"
  os_sku                  = each.value.os_sku
  os_disk_type            = each.value.os_disk_type
  os_disk_size_gb         = each.value.os_disk_size_gb
  host_encryption_enabled = var.host_encryption_enabled
  node_public_ip_enabled  = false
  node_labels             = each.value.node_labels
  node_taints             = each.value.node_taints
  priority                = each.value.priority
  eviction_policy         = each.value.priority == "Spot" ? "Delete" : null
  spot_max_price          = each.value.priority == "Spot" ? each.value.spot_max_price : null
  tags                    = var.tags

  # Surge upgrades are not supported on Spot pools.
  dynamic "upgrade_settings" {
    for_each = each.value.priority == "Spot" ? [] : [1]

    content {
      max_surge                     = each.value.max_surge
      drain_timeout_in_minutes      = 30
      node_soak_duration_in_minutes = 0
    }
  }

  lifecycle {
    ignore_changes = [node_count]
  }
}

resource "azurerm_monitor_diagnostic_setting" "control_plane" {
  count = length(var.control_plane_log_categories) > 0 ? 1 : 0

  name                           = "diag-aks-control-plane"
  target_resource_id             = azurerm_kubernetes_cluster.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  dynamic "enabled_log" {
    for_each = toset(var.control_plane_log_categories)

    content {
      category = enabled_log.value
    }
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

# With managed-identity auth, Container Insights needs an explicit data
# collection rule. The CLI creates one for you; Terraform does not.
resource "azurerm_monitor_data_collection_rule" "container_insights" {
  count = var.container_insights_enabled ? 1 : 0

  name                = "MSCI-${var.location}-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  kind                = "Linux"
  tags                = var.tags

  destinations {
    log_analytics {
      name                  = "ciworkspace"
      workspace_resource_id = var.log_analytics_workspace_id
    }
  }

  data_flow {
    streams      = ["Microsoft-ContainerInsights-Group-Default"]
    destinations = ["ciworkspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = ["Microsoft-ContainerInsights-Group-Default"]
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "1m"
          namespaceFilteringMode = "Exclude"
          namespaces             = ["kube-system", "gatekeeper-system"]
          enableContainerLogV2   = true
        }
      })
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "container_insights" {
  count = var.container_insights_enabled ? 1 : 0

  name                    = "ContainerInsightsExtension"
  target_resource_id      = azurerm_kubernetes_cluster.this.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights[0].id
  description             = "Container Insights collection for ${var.name}."
}
