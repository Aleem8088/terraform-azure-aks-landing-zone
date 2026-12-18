# identity

User-assigned managed identities, their federated credentials, and their Azure RBAC role assignments. The env stacks call it twice:

- **cluster identities** (control plane and kubelet) before the cluster exists, with Network Contributor on the node subnet and AcrPull on the registry;
- **workload identities** after the cluster exists, each federated to one Kubernetes service account through the cluster's OIDC issuer.

Role assignment keys are your own static strings, so `for_each` stays plannable even when scopes are only known after apply. Owner and role-administration roles are rejected, and service account subjects must be exact (`system:serviceaccount:<ns>:<sa>`): Entra ID does not support wildcards, so a typo would silently never match.

## Usage

```hcl
module "workload_identity" {
  source = "../../modules/identity"

  location            = "westeurope"
  resource_group_name = "rg-akslz-prod-aks"

  identities = {
    id-akslz-prod-orders = {
      federated_credentials = {
        aks-orders = {
          issuer  = module.aks.oidc_issuer_url
          subject = "system:serviceaccount:orders:orders-api"
        }
      }
    }
  }

  role_assignments = {
    orders_kv = {
      identity             = "id-akslz-prod-orders"
      scope                = module.key_vault.id
      role_definition_name = "Key Vault Secrets User"
    }
  }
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
| [azurerm_federated_identity_credential.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/federated_identity_credential) | resource |
| [azurerm_role_assignment.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_user_assigned_identity.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/user_assigned_identity) | resource |

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| identities | User-assigned managed identities to create, keyed by identity name.<br/>federated_credentials (optional) trust an external OIDC issuer, for example an AKS<br/>cluster's issuer with subject 'system:serviceaccount:<namespace>:<service-account>'. | <pre>map(object({<br/>    federated_credentials = optional(map(object({<br/>      issuer   = string<br/>      subject  = string<br/>      audience = optional(string, "api://AzureADTokenExchange")<br/>    })), {})<br/>  }))</pre> | n/a | yes |
| location | Azure region for the user-assigned identities. | `string` | n/a | yes |
| resource_group_name | Name of the existing resource group for the identities. | `string` | n/a | yes |
| role_assignments | Azure RBAC assignments for the identities above, keyed by a stable name.<br/>identity must be a key of var.identities. Keys must be static strings so the plan<br/>is stable even when scope IDs are only known after apply. | <pre>map(object({<br/>    identity             = string<br/>    scope                = string<br/>    role_definition_name = string<br/>    description          = optional(string)<br/>  }))</pre> | `{}` | no |
| tags | Tags applied to the identities. | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| client_ids | Map of identity name to client ID. Put this in the azure.workload.identity/client-id service account annotation. |
| federated_credential_subjects | Map of '<identity>/<credential>' to the subject it trusts. |
| ids | Map of identity name to resource ID. |
| principal_ids | Map of identity name to principal (object) ID. |
| role_assignment_ids | Map of role assignment key to role assignment ID. Useful for depends_on. |
<!-- END_TF_DOCS -->
