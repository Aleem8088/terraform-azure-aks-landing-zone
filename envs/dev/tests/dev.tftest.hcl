# Plans the whole dev composition against a mocked azurerm provider.
# Values come from envs/dev/terraform.tfvars plus the overrides below.

mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  admin_group_object_ids          = ["22222222-2222-2222-2222-222222222222"]
  api_server_authorized_ip_ranges = ["203.0.113.0/24"]
}

run "dev_is_public_but_restricted" {
  command = plan

  assert {
    condition     = output.aks_security_posture.private_cluster_enabled == false
    error_message = "Dev API server is public (restricted by IP)."
  }

  assert {
    condition     = output.aks_security_posture.local_account_disabled == true && output.aks_security_posture.azure_rbac_enabled == true
    error_message = "Dev still uses Entra ID only: no local accounts."
  }

  assert {
    condition     = output.aks_security_posture.defender_enabled == false
    error_message = "Defender is off in dev to keep cost down."
  }

  assert {
    condition     = module.key_vault.public_network_access_enabled == true
    error_message = "Dev Key Vault is reachable from the authorized ranges."
  }
}

run "dev_full_mocked_apply" {
  command = apply

  assert {
    condition     = contains(keys(output.workload_identity_client_ids), "id-akslz-dev-sampleapp")
    error_message = "The sample workload identity from terraform.tfvars should exist."
  }

  assert {
    condition     = length(module.aks.user_node_pool_ids) == 2
    error_message = "Dev has an on-demand and a spot user pool."
  }
}

run "dev_needs_authorized_ranges" {
  command = plan

  variables {
    api_server_authorized_ip_ranges = []
  }

  expect_failures = [var.api_server_authorized_ip_ranges]
}

run "dev_rejects_huge_authorized_range" {
  command = plan

  variables {
    api_server_authorized_ip_ranges = ["10.0.0.0/8"]
  }

  expect_failures = [var.api_server_authorized_ip_ranges]
}
