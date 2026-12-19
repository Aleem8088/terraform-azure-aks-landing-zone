# Runs with `terraform test` and no Azure credentials: the provider is mocked,
# so these tests check what this module asks Azure for, not what Azure does.

mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  name                       = "aks-test"
  location                   = "westeurope"
  resource_group_name        = "rg-test"
  dns_prefix                 = "aks-test"
  tenant_id                  = "11111111-1111-1111-1111-111111111111"
  admin_group_object_ids     = ["22222222-2222-2222-2222-222222222222"]
  control_plane_identity_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-cp"
  vnet_subnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-aks-nodes"
  log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.OperationalInsights/workspaces/log-test"
  kubelet_identity = {
    client_id                 = "33333333-3333-3333-3333-333333333333"
    object_id                 = "44444444-4444-4444-4444-444444444444"
    user_assigned_identity_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-kubelet"
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.this.local_account_disabled == true
    error_message = "Local accounts must be disabled."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled == true
    error_message = "Azure RBAC for Kubernetes authorization must be on."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oidc_issuer_enabled && azurerm_kubernetes_cluster.this.workload_identity_enabled
    error_message = "OIDC issuer and workload identity must both be enabled."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled == true && azurerm_kubernetes_cluster.this.private_cluster_public_fqdn_enabled == false
    error_message = "The module default must be a private cluster without a public FQDN."
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.api_server_access_profile) == 0
    error_message = "Private clusters must not get an authorized IP profile."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.network_profile[0].network_plugin == "azure" &&
      azurerm_kubernetes_cluster.this.network_profile[0].network_plugin_mode == "overlay" &&
      azurerm_kubernetes_cluster.this.network_profile[0].network_data_plane == "cilium" &&
      azurerm_kubernetes_cluster.this.network_profile[0].network_policy == "cilium"
    )
    error_message = "Expected Azure CNI Overlay with the Cilium data plane and policy engine."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.identity[0].type == "UserAssigned"
    error_message = "The control plane must use a user-assigned identity."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.default_node_pool[0].only_critical_addons_enabled &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].auto_scaling_enabled &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].min_count == 3 &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].node_public_ip_enabled == false &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].host_encryption_enabled == true
    )
    error_message = "System pool must be tainted for critical add-ons, autoscaled from 3 nodes, without public IPs."
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.this.default_node_pool[0].zones) == toset(["1", "2", "3"])
    error_message = "System pool must span three zones by default."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.sku_tier == "Standard"
    error_message = "Default control plane tier must be Standard (uptime SLA)."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.maintenance_window_auto_upgrade[0].day_of_week == "Sunday" &&
      azurerm_kubernetes_cluster.this.maintenance_window_node_os[0].day_of_week == "Saturday"
    )
    error_message = "Default maintenance windows should be on the weekend."
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.oms_agent) == 1 && azurerm_kubernetes_cluster.this.oms_agent[0].msi_auth_for_monitoring_enabled
    error_message = "Container Insights should be on by default with managed identity auth."
  }

  assert {
    condition     = length(azurerm_monitor_data_collection_rule.container_insights) == 1 && length(azurerm_monitor_data_collection_rule_association.container_insights) == 1
    error_message = "Container Insights needs its data collection rule and association."
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.microsoft_defender) == 0
    error_message = "Defender is opt-in."
  }

  assert {
    condition     = length(azurerm_monitor_diagnostic_setting.control_plane) == 1
    error_message = "Control plane logs should go to Log Analytics by default."
  }
}

run "public_cluster_without_authorized_ranges_is_rejected" {
  command = plan

  variables {
    private_cluster_enabled = false
  }

  expect_failures = [var.api_server_authorized_ip_ranges]
}

run "public_cluster_with_authorized_ranges" {
  command = plan

  variables {
    private_cluster_enabled         = false
    api_server_authorized_ip_ranges = ["203.0.113.0/24"]
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled == false
    error_message = "Cluster should be public."
  }

  assert {
    condition     = contains(azurerm_kubernetes_cluster.this.api_server_access_profile[0].authorized_ip_ranges, "203.0.113.0/24")
    error_message = "Authorized ranges must be passed to the API server profile."
  }
}

run "authorized_ranges_on_private_cluster_are_rejected" {
  command = plan

  variables {
    api_server_authorized_ip_ranges = ["203.0.113.0/24"]
  }

  expect_failures = [var.api_server_authorized_ip_ranges]
}

run "open_world_authorized_range_is_rejected" {
  command = plan

  variables {
    private_cluster_enabled         = false
    api_server_authorized_ip_ranges = ["0.0.0.0/0"]
  }

  expect_failures = [var.api_server_authorized_ip_ranges]
}

run "invalid_kubernetes_version_is_rejected" {
  command = plan

  variables {
    kubernetes_version = "latest"
  }

  expect_failures = [var.kubernetes_version]
}

run "admin_group_is_required" {
  command = plan

  variables {
    admin_group_object_ids = []
  }

  expect_failures = [var.admin_group_object_ids]
}

run "overlapping_service_and_pod_cidrs_are_rejected" {
  command = plan

  variables {
    service_cidr   = "192.168.0.0/20"
    dns_service_ip = "192.168.0.10"
  }

  expect_failures = [var.service_cidr]
}

run "dns_service_ip_outside_service_cidr_is_rejected" {
  command = plan

  variables {
    dns_service_ip = "10.0.0.10"
  }

  expect_failures = [var.dns_service_ip]
}

run "bad_maintenance_window_is_rejected" {
  command = plan

  variables {
    maintenance_windows = {
      auto_upgrade = { start_time = "25:00" }
    }
  }

  expect_failures = [var.maintenance_windows]
}

run "node_image_channel_needs_node_image_os_channel" {
  command = plan

  variables {
    automatic_upgrade_channel = "node-image"
    node_os_upgrade_channel   = "SecurityPatch"
  }

  expect_failures = [var.node_os_upgrade_channel]
}

run "user_pool_min_above_max_is_rejected" {
  command = plan

  variables {
    user_node_pools = {
      apps = { vm_size = "Standard_D4ds_v5", min_count = 5, max_count = 2 }
    }
  }

  expect_failures = [var.user_node_pools]
}

run "low_max_pods_is_rejected" {
  command = plan

  variables {
    system_node_pool = { max_pods = 30 }
  }

  expect_failures = [var.system_node_pool]
}

run "user_pool_name_rules" {
  command = plan

  variables {
    user_node_pools = {
      "Apps-Pool" = { vm_size = "Standard_D4ds_v5", min_count = 1, max_count = 2 }
    }
  }

  expect_failures = [var.user_node_pools]
}

run "user_and_spot_pools" {
  command = plan

  variables {
    user_node_pools = {
      apps = {
        vm_size     = "Standard_D4ds_v5"
        min_count   = 2
        max_count   = 6
        node_labels = { "workload-class" = "general" }
      }
      spot = {
        vm_size   = "Standard_D4ds_v5"
        min_count = 0
        max_count = 3
        priority  = "Spot"
      }
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.user["apps"].mode == "User" && azurerm_kubernetes_cluster_node_pool.user["apps"].auto_scaling_enabled
    error_message = "User pools must be mode User with autoscaling."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.user["apps"].vnet_subnet_id == var.vnet_subnet_id
    error_message = "User pools default to the cluster subnet."
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster_node_pool.user["apps"].upgrade_settings) == 1
    error_message = "Regular pools use surge upgrades."
  }

  assert {
    condition     = contains(azurerm_kubernetes_cluster_node_pool.user["spot"].node_taints, "kubernetes.azure.com/scalesetpriority=spot:NoSchedule")
    error_message = "Spot pools must carry the spot taint so only tolerant pods land there."
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.user["spot"].eviction_policy == "Delete" && length(azurerm_kubernetes_cluster_node_pool.user["spot"].upgrade_settings) == 0
    error_message = "Spot pools delete on eviction and do not use surge upgrades."
  }
}

run "defender_on_insights_off" {
  command = plan

  variables {
    defender_enabled           = true
    container_insights_enabled = false
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.microsoft_defender) == 1
    error_message = "Defender block expected."
  }

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.oms_agent) == 0 && length(azurerm_monitor_data_collection_rule.container_insights) == 0
    error_message = "No Container Insights resources expected."
  }
}

run "monitoring_without_workspace_is_rejected" {
  command = plan

  variables {
    log_analytics_workspace_id = null
  }

  expect_failures = [azurerm_kubernetes_cluster.this]
}

run "calico_uses_azure_data_plane" {
  command = plan

  variables {
    network_policy = "calico"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_data_plane == "azure"
    error_message = "Calico must run on the Azure data plane."
  }
}

run "outputs_after_apply" {
  command = apply

  assert {
    condition     = output.security_posture.local_account_disabled && output.security_posture.private_cluster_enabled
    error_message = "security_posture output must reflect the cluster settings."
  }

  assert {
    condition     = output.oidc_issuer_url == azurerm_kubernetes_cluster.this.oidc_issuer_url
    error_message = "oidc_issuer_url output must come from the cluster."
  }
}
