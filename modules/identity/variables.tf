variable "location" {
  description = "Azure region for the user-assigned identities."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be the short region name in lower case without spaces, for example 'westeurope'."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group for the identities."
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be 1-90 characters."
  }
}

variable "identities" {
  description = <<-EOT
    User-assigned managed identities to create, keyed by identity name.
    federated_credentials (optional) trust an external OIDC issuer, for example an AKS
    cluster's issuer with subject 'system:serviceaccount:<namespace>:<service-account>'.
  EOT
  type = map(object({
    federated_credentials = optional(map(object({
      issuer   = string
      subject  = string
      audience = optional(string, "api://AzureADTokenExchange")
    })), {})
  }))

  validation {
    condition     = alltrue([for name, _ in var.identities : can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{2,127}$", name))])
    error_message = "Identity names must be 3-128 characters of letters, digits, '-' or '_', starting with a letter or digit."
  }

  validation {
    condition = alltrue(flatten([
      for identity in var.identities : [
        for fc_name, fc in identity.federated_credentials : can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{2,119}$", fc_name))
      ]
    ]))
    error_message = "Federated credential names must be 3-120 characters of letters, digits, '-' or '_'."
  }

  validation {
    condition = alltrue(flatten([
      for identity in var.identities : [
        for fc in identity.federated_credentials : startswith(fc.issuer, "https://")
      ]
    ]))
    error_message = "Federated credential issuers must be https URLs."
  }

  validation {
    condition = alltrue(flatten([
      for identity in var.identities : [
        for fc in identity.federated_credentials :
        !startswith(fc.subject, "system:serviceaccount:") || can(regex("^system:serviceaccount:[a-z0-9]([-a-z0-9]*[a-z0-9])?:[a-z0-9]([-a-z0-9.]*[a-z0-9])?$", fc.subject))
      ]
    ]))
    error_message = "Kubernetes subjects must look like 'system:serviceaccount:<namespace>:<service-account>' using valid DNS-1123 names. Wildcards are not supported by Entra ID."
  }

  validation {
    condition = alltrue([
      for identity in var.identities : length(identity.federated_credentials) <= 20
    ])
    error_message = "Entra ID allows at most 20 federated credentials per managed identity."
  }
}

variable "role_assignments" {
  description = <<-EOT
    Azure RBAC assignments for the identities above, keyed by a stable name.
    identity must be a key of var.identities. Keys must be static strings so the plan
    is stable even when scope IDs are only known after apply.
  EOT
  type = map(object({
    identity             = string
    scope                = string
    role_definition_name = string
    description          = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for ra in var.role_assignments : contains(keys(var.identities), ra.identity)])
    error_message = "Every role_assignments[*].identity must match a key in identities."
  }

  validation {
    condition = alltrue([
      for ra in var.role_assignments : !contains(["Owner", "User Access Administrator", "Role Based Access Control Administrator"], ra.role_definition_name)
    ])
    error_message = "Owner and role-administration roles are not allowed for workload or cluster identities."
  }
}

variable "tags" {
  description = "Tags applied to the identities."
  type        = map(string)
  default     = {}
}
