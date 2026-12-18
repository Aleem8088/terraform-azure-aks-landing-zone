mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  name                = "kv-test-001"
  location            = "westeurope"
  resource_group_name = "rg-test"
  tenant_id           = "11111111-1111-1111-1111-111111111111"

  private_endpoint = {
    subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-private-endpoints"
    private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
  }

  role_assignments = {
    app_reads_secrets = {
      principal_id         = "55555555-5555-5555-5555-555555555555"
      role_definition_name = "Key Vault Secrets User"
      principal_type       = "ServicePrincipal"
    }
  }
}

run "private_rbac_vault" {
  command = plan

  assert {
    condition     = azurerm_key_vault.this.rbac_authorization_enabled == true
    error_message = "Vault must use RBAC, not access policies."
  }

  assert {
    condition     = azurerm_key_vault.this.purge_protection_enabled && azurerm_key_vault.this.soft_delete_retention_days == 90
    error_message = "Purge protection on with 90-day soft delete by default."
  }

  assert {
    condition     = azurerm_key_vault.this.public_network_access_enabled == false
    error_message = "Public access must be off by default."
  }

  assert {
    condition     = azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    error_message = "Firewall default action must be Deny."
  }

  assert {
    condition     = azurerm_private_endpoint.this[0].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "Private endpoint must target the 'vault' sub-resource."
  }

  assert {
    condition     = azurerm_role_assignment.this["app_reads_secrets"].role_definition_name == "Key Vault Secrets User"
    error_message = "Role assignment should be created as given."
  }
}

run "public_vault_with_ip_allowlist" {
  command = plan

  variables {
    public_network_access_enabled = true
    allowed_ip_ranges             = ["203.0.113.0/24"]
    private_endpoint              = null
  }

  assert {
    condition     = azurerm_key_vault.this.network_acls[0].default_action == "Deny" && contains(azurerm_key_vault.this.network_acls[0].ip_rules, "203.0.113.0/24")
    error_message = "Public vaults still deny by default and only allow listed ranges."
  }
}

run "private_without_endpoint_is_unreachable" {
  command = plan

  variables {
    private_endpoint = null
  }

  expect_failures = [var.public_network_access_enabled]
}

run "soft_delete_below_minimum_is_rejected" {
  command = plan

  variables {
    soft_delete_retention_days = 3
  }

  expect_failures = [var.soft_delete_retention_days]
}

run "broad_roles_are_rejected" {
  command = plan

  variables {
    role_assignments = {
      too_much = {
        principal_id         = "55555555-5555-5555-5555-555555555555"
        role_definition_name = "Owner"
      }
    }
  }

  expect_failures = [var.role_assignments]
}

run "long_name_is_rejected" {
  command = plan

  variables {
    name = "kv-this-name-is-far-too-long"
  }

  expect_failures = [var.name]
}

run "tenant_must_be_guid" {
  command = plan

  variables {
    tenant_id = "contoso.onmicrosoft.com"
  }

  expect_failures = [var.tenant_id]
}
