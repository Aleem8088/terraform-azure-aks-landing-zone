mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  name                = "acrtest001"
  location            = "westeurope"
  resource_group_name = "rg-test"

  private_endpoint = {
    subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-private-endpoints"
    private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/privateDnsZones/privatelink.azurecr.io"
  }

  diagnostics = {
    log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.OperationalInsights/workspaces/log-test"
  }
}

run "private_premium_registry" {
  command = plan

  assert {
    condition     = azurerm_container_registry.this.sku == "Premium"
    error_message = "Default SKU must be Premium."
  }

  assert {
    condition     = azurerm_container_registry.this.admin_enabled == false && azurerm_container_registry.this.anonymous_pull_enabled == false
    error_message = "Admin user and anonymous pull must be off."
  }

  assert {
    condition     = azurerm_container_registry.this.public_network_access_enabled == false && azurerm_container_registry.this.export_policy_enabled == false
    error_message = "A private registry must also block exports."
  }

  assert {
    condition     = azurerm_container_registry.this.zone_redundancy_enabled && azurerm_container_registry.this.data_endpoint_enabled
    error_message = "Zone redundancy and dedicated data endpoints are on by default."
  }

  assert {
    condition     = azurerm_container_registry.this.retention_policy_in_days == 7
    error_message = "Untagged manifests are purged after 7 days by default."
  }

  assert {
    condition     = azurerm_private_endpoint.this[0].private_service_connection[0].subresource_names == tolist(["registry"])
    error_message = "The private endpoint must target the 'registry' sub-resource."
  }

  assert {
    condition     = length(azurerm_private_endpoint.this[0].private_dns_zone_group) == 1
    error_message = "A DNS zone group is created when a zone ID is given."
  }

  assert {
    condition     = length(azurerm_monitor_diagnostic_setting.this) == 1
    error_message = "Diagnostics must be configured when a workspace is given."
  }
}

run "public_standard_registry" {
  command = plan

  variables {
    sku                              = "Standard"
    public_network_access_enabled    = true
    zone_redundancy_enabled          = false
    data_endpoint_enabled            = false
    untagged_manifest_retention_days = null
    private_endpoint                 = null
    diagnostics                      = null
  }

  assert {
    condition     = length(azurerm_private_endpoint.this) == 0 && length(azurerm_monitor_diagnostic_setting.this) == 0
    error_message = "No private endpoint or diagnostics expected."
  }

  assert {
    condition     = azurerm_container_registry.this.export_policy_enabled == true && azurerm_container_registry.this.admin_enabled == false
    error_message = "A public registry keeps export on but the admin user stays off."
  }
}

run "premium_public_with_ip_allowlist" {
  command = plan

  variables {
    public_network_access_enabled = true
    allowed_ip_ranges             = ["203.0.113.0/24"]
    private_endpoint              = null
  }

  assert {
    condition     = azurerm_container_registry.this.network_rule_set[0].default_action == "Deny"
    error_message = "IP allowlist must default to deny."
  }
}

run "private_endpoint_needs_premium" {
  command = plan

  variables {
    sku                              = "Standard"
    public_network_access_enabled    = true
    zone_redundancy_enabled          = false
    data_endpoint_enabled            = false
    untagged_manifest_retention_days = null
  }

  expect_failures = [var.private_endpoint]
}

run "private_without_endpoint_is_unreachable" {
  command = plan

  variables {
    private_endpoint = null
  }

  expect_failures = [var.public_network_access_enabled]
}

run "replica_in_home_region_is_rejected" {
  command = plan

  variables {
    georeplication_locations = [{ location = "westeurope" }]
  }

  expect_failures = [var.georeplication_locations]
}

run "name_with_dash_is_rejected" {
  command = plan

  variables {
    name = "acr-test-001"
  }

  expect_failures = [var.name]
}
