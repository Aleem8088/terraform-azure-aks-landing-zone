locals {
  federated_credentials = merge([
    for identity_name, identity in var.identities : {
      for fc_name, fc in identity.federated_credentials : "${identity_name}/${fc_name}" => merge(fc, {
        identity = identity_name
        name     = fc_name
      })
    }
  ]...)
}

resource "azurerm_user_assigned_identity" "this" {
  for_each = var.identities

  name                = each.key
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "this" {
  for_each = local.federated_credentials

  name                      = each.value.name
  user_assigned_identity_id = azurerm_user_assigned_identity.this[each.value.identity].id
  issuer                    = each.value.issuer
  subject                   = each.value.subject
  audience                  = [each.value.audience]
}

resource "azurerm_role_assignment" "this" {
  for_each = var.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role_definition_name
  principal_id         = azurerm_user_assigned_identity.this[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
  description          = each.value.description
  # New identities can take a while to replicate in Entra ID; this avoids PrincipalNotFound on first apply.
  skip_service_principal_aad_check = true
}
