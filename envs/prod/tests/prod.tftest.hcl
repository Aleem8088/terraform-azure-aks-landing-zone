# Plans the whole prod composition against a mocked azurerm provider.
# Values come from envs/prod/terraform.tfvars plus the overrides below.

mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  admin_group_object_ids = ["22222222-2222-2222-2222-222222222222"]
}

run "prod_is_private_and_locked_down" {
  command = plan

  assert {
    condition     = output.aks_security_posture.private_cluster_enabled == true
    error_message = "Prod API server must be private."
  }

  assert {
    condition     = output.aks_security_posture.local_account_disabled == true
    error_message = "Prod must not have local accounts."
  }

  assert {
    condition     = output.aks_security_posture.azure_rbac_enabled && output.aks_security_posture.workload_identity_enabled && output.aks_security_posture.oidc_issuer_enabled
    error_message = "Prod needs Azure RBAC, workload identity and the OIDC issuer."
  }

  assert {
    condition     = output.aks_security_posture.network_plugin_mode == "overlay" && output.aks_security_posture.network_policy == "cilium"
    error_message = "Prod uses CNI Overlay with Cilium."
  }

  assert {
    condition     = output.aks_security_posture.defender_enabled && output.aks_security_posture.azure_policy_enabled
    error_message = "Prod runs the Defender sensor and the Azure Policy add-on."
  }

  assert {
    condition     = module.acr.public_network_access_enabled == false && module.key_vault.public_network_access_enabled == false
    error_message = "Registry and Key Vault must not be publicly reachable in prod."
  }

  assert {
    condition     = output.egress_via_firewall == false && output.aks_security_posture.outbound_type == "loadBalancer"
    error_message = "Without a hub firewall, egress uses the standard load balancer."
  }

  assert {
    condition     = toset(keys(module.network.private_dns_zone_ids)) == toset(["privatelink.azurecr.io", "privatelink.vaultcore.azure.net"])
    error_message = "Prod creates the privatelink zones for ACR and Key Vault."
  }
}

run "prod_hub_spoke_egress_through_firewall" {
  command = plan

  variables {
    hub_peering = {
      remote_virtual_network_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-hub/providers/Microsoft.Network/virtualNetworks/vnet-hub"
    }
    egress_firewall_private_ip = "10.0.1.4"
  }

  assert {
    condition     = output.egress_via_firewall && output.aks_security_posture.outbound_type == "userDefinedRouting"
    error_message = "With a firewall, AKS must use userDefinedRouting."
  }

  assert {
    condition     = module.network.firewall_routed_subnet_names == tolist(["snet-aks-nodes"])
    error_message = "Only the node subnet is routed through the firewall."
  }

  assert {
    condition     = contains(keys(module.cluster_identity.role_assignment_ids), "control_plane_route_table")
    error_message = "The control plane identity needs rights on the route table."
  }
}

run "prod_full_mocked_apply" {
  command = apply

  assert {
    condition     = length(output.workload_identity_client_ids) == 1 && contains(keys(output.workload_identity_client_ids), "id-akslz-prod-sampleapp")
    error_message = "The sample workload identity from terraform.tfvars should exist."
  }

  assert {
    condition     = can(regex("^acrakslzprod[0-9a-f]{6}$", module.acr.name)) && can(regex("^kv-akslz-prod-[0-9a-f]{6}$", module.key_vault.name))
    error_message = "Globally unique names should carry the 6-character subscription-derived suffix."
  }

  assert {
    condition     = length(module.key_vault.name) <= 24
    error_message = "Key Vault names are capped at 24 characters."
  }
}

run "firewall_without_hub_is_rejected" {
  command = plan

  variables {
    egress_firewall_private_ip = "10.0.1.4"
  }

  expect_failures = [var.egress_firewall_private_ip]
}

run "admin_group_is_required" {
  command = plan

  variables {
    admin_group_object_ids = []
  }

  expect_failures = [var.admin_group_object_ids]
}

run "region_without_zones_is_rejected" {
  command = plan

  variables {
    location = "westus"
  }

  expect_failures = [var.location]
}

run "vnet_overlapping_pod_cidr_is_rejected" {
  command = plan

  variables {
    address_space = "192.168.0.0/16"
  }

  expect_failures = [var.address_space]
}
