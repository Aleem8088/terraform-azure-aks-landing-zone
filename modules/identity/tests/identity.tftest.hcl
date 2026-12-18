mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  location            = "westeurope"
  resource_group_name = "rg-test"

  identities = {
    id-sample-app = {
      federated_credentials = {
        aks-sample-app = {
          issuer  = "https://westeurope.oic.prod-aks.azure.com/11111111-1111-1111-1111-111111111111/22222222-2222-2222-2222-222222222222/"
          subject = "system:serviceaccount:sample-app:sample-app"
        }
      }
    }
    id-kubelet = {}
  }

  role_assignments = {
    sample_app_kv = {
      identity             = "id-sample-app"
      scope                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
      role_definition_name = "Key Vault Secrets User"
    }
    kubelet_acr = {
      identity             = "id-kubelet"
      scope                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.ContainerRegistry/registries/acrtest"
      role_definition_name = "AcrPull"
    }
  }
}

run "identities_and_federation" {
  command = plan

  assert {
    condition     = length(azurerm_user_assigned_identity.this) == 2
    error_message = "Two identities expected."
  }

  assert {
    condition     = azurerm_federated_identity_credential.this["id-sample-app/aks-sample-app"].subject == "system:serviceaccount:sample-app:sample-app"
    error_message = "Federated credential must trust exactly the sample-app service account."
  }

  assert {
    condition     = azurerm_federated_identity_credential.this["id-sample-app/aks-sample-app"].audience == tolist(["api://AzureADTokenExchange"])
    error_message = "Default audience must be the Entra token exchange audience."
  }

  assert {
    condition     = azurerm_role_assignment.this["kubelet_acr"].role_definition_name == "AcrPull" && azurerm_role_assignment.this["kubelet_acr"].principal_type == "ServicePrincipal"
    error_message = "Role assignments must be created for service principals."
  }
}

# A mocked apply runs the provider's own ID and UUID validation on the
# values flowing between resources, which a plan alone does not.
run "mocked_apply_passes_provider_validation" {
  command = apply

  assert {
    condition     = azurerm_role_assignment.this["sample_app_kv"].principal_id == azurerm_user_assigned_identity.this["id-sample-app"].principal_id
    error_message = "Role assignment must use the principal ID of the identity it names."
  }

  assert {
    condition     = azurerm_federated_identity_credential.this["id-sample-app/aks-sample-app"].user_assigned_identity_id == azurerm_user_assigned_identity.this["id-sample-app"].id
    error_message = "Federated credential must hang off the identity's resource ID."
  }

  assert {
    condition     = output.client_ids["id-sample-app"] == azurerm_user_assigned_identity.this["id-sample-app"].client_id
    error_message = "client_ids output must expose each identity's client ID."
  }
}

run "unknown_identity_reference_is_rejected" {
  command = plan

  variables {
    role_assignments = {
      typo = {
        identity             = "id-does-not-exist"
        scope                = "/subscriptions/00000000-0000-0000-0000-000000000000"
        role_definition_name = "Reader"
      }
    }
  }

  expect_failures = [var.role_assignments]
}

run "owner_role_is_rejected" {
  command = plan

  variables {
    role_assignments = {
      escalate = {
        identity             = "id-kubelet"
        scope                = "/subscriptions/00000000-0000-0000-0000-000000000000"
        role_definition_name = "Owner"
      }
    }
  }

  expect_failures = [var.role_assignments]
}

run "wildcard_service_account_subject_is_rejected" {
  command = plan

  variables {
    identities = {
      id-sample-app = {
        federated_credentials = {
          any-sa = {
            issuer  = "https://westeurope.oic.prod-aks.azure.com/tenant/cluster/"
            subject = "system:serviceaccount:sample-app:*"
          }
        }
      }
    }
    role_assignments = {}
  }

  expect_failures = [var.identities]
}

run "http_issuer_is_rejected" {
  command = plan

  variables {
    identities = {
      id-sample-app = {
        federated_credentials = {
          plain-http = {
            issuer  = "http://issuer.example.com/"
            subject = "system:serviceaccount:sample-app:sample-app"
          }
        }
      }
    }
    role_assignments = {}
  }

  expect_failures = [var.identities]
}
