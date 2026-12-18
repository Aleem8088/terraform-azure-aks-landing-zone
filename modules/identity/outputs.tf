output "ids" {
  description = "Map of identity name to resource ID."
  value       = { for name, id in azurerm_user_assigned_identity.this : name => id.id }
}

output "client_ids" {
  description = "Map of identity name to client ID. Put this in the azure.workload.identity/client-id service account annotation."
  value       = { for name, id in azurerm_user_assigned_identity.this : name => id.client_id }
}

output "principal_ids" {
  description = "Map of identity name to principal (object) ID."
  value       = { for name, id in azurerm_user_assigned_identity.this : name => id.principal_id }
}

output "federated_credential_subjects" {
  description = "Map of '<identity>/<credential>' to the subject it trusts."
  value       = { for key, fc in azurerm_federated_identity_credential.this : key => fc.subject }
}

output "role_assignment_ids" {
  description = "Map of role assignment key to role assignment ID. Useful for depends_on."
  value       = { for key, ra in azurerm_role_assignment.this : key => ra.id }
}
