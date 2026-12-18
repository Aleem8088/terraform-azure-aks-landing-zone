data "azurerm_client_config" "current" {}

locals {
  environment = "dev"
  name        = "${var.workload}-${local.environment}"
  suffix      = substr(sha256("${data.azurerm_client_config.current.subscription_id}/${local.name}/${var.location}"), 0, 6)

  tags = merge(var.tags, {
    environment = local.environment
    workload    = var.workload
    managed-by  = "terraform"
    source      = "terraform-azure-aks-landing-zone/envs/dev"
  })

  nodes_subnet = "snet-aks-nodes"
}

resource "azurerm_resource_group" "network" {
  name     = "rg-${local.name}-network"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "platform" {
  name     = "rg-${local.name}-platform"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "aks" {
  name     = "rg-${local.name}-aks"
  location = var.location
  tags     = local.tags
}

module "network" {
  source = "../../modules/network"

  name                = "vnet-${local.name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.network.name
  address_space       = [var.address_space]
  tags                = local.tags

  subnets = {
    (local.nodes_subnet) = {
      address_prefix = cidrsubnet(var.address_space, 8, 0)
    }
  }
}

module "log_analytics" {
  source = "../../modules/log-analytics"

  name                = "log-${local.name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  retention_in_days   = 30
  # A runaway debug log in dev should not become a surprise bill.
  daily_quota_gb = 2
  tags           = local.tags
}

# Dev trades private endpoints for cost: Standard ACR (no private link) and a
# Key Vault reachable only from the authorized ranges. Prod uses Premium + PEs.
module "acr" {
  source = "../../modules/container-registry"

  name                             = "acr${var.workload}${local.environment}${local.suffix}"
  location                         = var.location
  resource_group_name              = azurerm_resource_group.platform.name
  sku                              = "Standard"
  public_network_access_enabled    = true
  zone_redundancy_enabled          = false
  data_endpoint_enabled            = false
  untagged_manifest_retention_days = null
  tags                             = local.tags

  diagnostics = {
    log_analytics_workspace_id = module.log_analytics.id
  }
}

module "key_vault" {
  source = "../../modules/key-vault"

  name                          = "kv-${var.workload}-${local.environment}-${local.suffix}"
  location                      = var.location
  resource_group_name           = azurerm_resource_group.platform.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  public_network_access_enabled = true
  allowed_ip_ranges             = var.api_server_authorized_ip_ranges
  purge_protection_enabled      = true
  soft_delete_retention_days    = 7
  tags                          = local.tags

  diagnostics = {
    log_analytics_workspace_id = module.log_analytics.id
  }
}

module "cluster_identity" {
  source = "../../modules/identity"

  location            = var.location
  resource_group_name = azurerm_resource_group.aks.name
  tags                = local.tags

  identities = {
    "id-${local.name}-control-plane" = {}
    "id-${local.name}-kubelet"       = {}
  }

  role_assignments = {
    control_plane_subnet = {
      identity             = "id-${local.name}-control-plane"
      scope                = module.network.subnet_ids[local.nodes_subnet]
      role_definition_name = "Network Contributor"
      description          = "AKS joins nodes and internal load balancers to the node subnet."
    }
    kubelet_acr_pull = {
      identity             = "id-${local.name}-kubelet"
      scope                = module.acr.id
      role_definition_name = "AcrPull"
      description          = "Nodes pull images from the platform registry."
    }
  }
}

resource "azurerm_role_assignment" "control_plane_kubelet_operator" {
  scope                            = module.cluster_identity.ids["id-${local.name}-kubelet"]
  role_definition_name             = "Managed Identity Operator"
  principal_id                     = module.cluster_identity.principal_ids["id-${local.name}-control-plane"]
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

module "aks" {
  source = "../../modules/aks"

  name                     = "aks-${local.name}"
  location                 = var.location
  resource_group_name      = azurerm_resource_group.aks.name
  node_resource_group_name = "rg-${local.name}-aks-nodes"
  dns_prefix               = "aks-${local.name}"
  tenant_id                = data.azurerm_client_config.current.tenant_id
  admin_group_object_ids   = var.admin_group_object_ids
  kubernetes_version       = var.kubernetes_version
  sku_tier                 = "Free"
  tags                     = local.tags

  control_plane_identity_id = module.cluster_identity.ids["id-${local.name}-control-plane"]
  kubelet_identity = {
    client_id                 = module.cluster_identity.client_ids["id-${local.name}-kubelet"]
    object_id                 = module.cluster_identity.principal_ids["id-${local.name}-kubelet"]
    user_assigned_identity_id = module.cluster_identity.ids["id-${local.name}-kubelet"]
  }

  # Public API server, locked to known ranges. Prod is private.
  private_cluster_enabled         = false
  api_server_authorized_ip_ranges = var.api_server_authorized_ip_ranges

  vnet_subnet_id = module.network.subnet_ids[local.nodes_subnet]
  network_policy = "cilium"
  outbound_type  = "loadBalancer"

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"
  maintenance_windows = {
    auto_upgrade = { frequency = "Weekly", day_of_week = "Tuesday", start_time = "06:00", duration = 4 }
    node_os      = { frequency = "Daily", start_time = "06:00", duration = 4 }
  }

  system_node_pool = {
    vm_size   = "Standard_D2ds_v5"
    min_count = 1
    max_count = 3
  }

  user_node_pools = {
    apps = {
      vm_size   = "Standard_D2ds_v5"
      min_count = 1
      max_count = 3
    }
    spot = {
      vm_size     = "Standard_D4ds_v5"
      min_count   = 0
      max_count   = 3
      priority    = "Spot"
      node_labels = { "workload-class" = "interruptible" }
    }
  }

  log_analytics_workspace_id         = module.log_analytics.id
  container_insights_enabled         = true
  defender_enabled                   = false
  azure_policy_enabled               = true
  key_vault_secrets_provider_enabled = true

  depends_on = [
    module.cluster_identity,
    azurerm_role_assignment.control_plane_kubelet_operator,
  ]
}

module "workload_identity" {
  source = "../../modules/identity"

  location            = var.location
  resource_group_name = azurerm_resource_group.aks.name
  tags                = local.tags

  identities = {
    for name, w in var.workload_identities : "id-${local.name}-${name}" => {
      federated_credentials = {
        "aks-${w.namespace}-${w.service_account}" = {
          issuer  = module.aks.oidc_issuer_url
          subject = "system:serviceaccount:${w.namespace}:${w.service_account}"
        }
      }
    }
  }

  role_assignments = {
    for name, w in var.workload_identities : "${name}_kv_secrets" => {
      identity             = "id-${local.name}-${name}"
      scope                = module.key_vault.id
      role_definition_name = "Key Vault Secrets User"
      description          = "Workload ${w.namespace}/${w.service_account} reads secrets."
    } if w.key_vault_secrets_reader
  }
}
