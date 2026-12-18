data "azurerm_client_config" "current" {}

locals {
  environment = "prod"
  name        = "${var.workload}-${local.environment}"

  # Globally unique names (ACR, Key Vault) get a short, stable suffix derived
  # from the subscription, so two subscriptions can run the same code.
  suffix = substr(sha256("${data.azurerm_client_config.current.subscription_id}/${local.name}/${var.location}"), 0, 6)

  tags = merge(var.tags, {
    environment = local.environment
    workload    = var.workload
    managed-by  = "terraform"
    source      = "terraform-azure-aks-landing-zone/envs/prod"
  })

  nodes_subnet             = "snet-aks-nodes"
  private_endpoints_subnet = "snet-private-endpoints"
  use_firewall             = var.egress_firewall_private_ip != null

  acr_dns_zone = "privatelink.azurecr.io"
  kv_dns_zone  = "privatelink.vaultcore.azure.net"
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

  name                       = "vnet-${local.name}"
  location                   = var.location
  resource_group_name        = azurerm_resource_group.network.name
  address_space              = [var.address_space]
  dns_servers                = var.dns_servers
  egress_firewall_private_ip = var.egress_firewall_private_ip
  hub_peering                = var.hub_peering
  private_dns_zones          = [local.acr_dns_zone, local.kv_dns_zone]
  tags                       = local.tags

  subnets = {
    (local.nodes_subnet) = {
      # Nodes only: with CNI Overlay pods take IPs from pod_cidr, so a /22 covers ~1000 nodes.
      address_prefix         = cidrsubnet(var.address_space, 6, 0)
      route_through_firewall = local.use_firewall
    }
    (local.private_endpoints_subnet) = {
      address_prefix                    = cidrsubnet(var.address_space, 8, 4)
      private_endpoint_network_policies = "Enabled"
      nsg_rules = [
        {
          name                       = "allow-https-from-vnet"
          priority                   = 100
          direction                  = "Inbound"
          access                     = "Allow"
          protocol                   = "Tcp"
          source_address_prefix      = "VirtualNetwork"
          destination_address_prefix = "*"
          destination_port_ranges    = ["443"]
          description                = "Private endpoints only serve HTTPS."
        },
        {
          name                       = "deny-all-other-inbound"
          priority                   = 4000
          direction                  = "Inbound"
          access                     = "Deny"
          protocol                   = "*"
          source_address_prefix      = "*"
          destination_address_prefix = "*"
          destination_port_ranges    = ["*"]
          description                = "Nothing else needs to reach private endpoints."
        },
      ]
    }
  }
}

module "log_analytics" {
  source = "../../modules/log-analytics"

  name                = "log-${local.name}"
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  retention_in_days   = 90
  tags                = local.tags
}

module "acr" {
  source = "../../modules/container-registry"

  name                          = "acr${var.workload}${local.environment}${local.suffix}"
  location                      = var.location
  resource_group_name           = azurerm_resource_group.platform.name
  sku                           = "Premium"
  public_network_access_enabled = false
  zone_redundancy_enabled       = true
  data_endpoint_enabled         = true
  tags                          = local.tags

  private_endpoint = {
    subnet_id           = module.network.subnet_ids[local.private_endpoints_subnet]
    private_dns_zone_id = module.network.private_dns_zone_ids[local.acr_dns_zone]
  }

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
  public_network_access_enabled = false
  purge_protection_enabled      = true
  soft_delete_retention_days    = 90
  tags                          = local.tags

  private_endpoint = {
    subnet_id           = module.network.subnet_ids[local.private_endpoints_subnet]
    private_dns_zone_id = module.network.private_dns_zone_ids[local.kv_dns_zone]
  }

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

  role_assignments = merge(
    {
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
    },
    local.use_firewall ? {
      control_plane_route_table = {
        identity             = "id-${local.name}-control-plane"
        scope                = module.network.route_table_id
        role_definition_name = "Network Contributor"
        description          = "AKS validates the egress route table when outbound_type is userDefinedRouting."
      }
    } : {}
  )
}

# The control plane assigns the kubelet identity to the node VMSS, which needs
# Managed Identity Operator on that identity. Kept outside the identity module
# because its scope is an output of that same module.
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
  sku_tier                 = "Standard"
  tags                     = local.tags

  control_plane_identity_id = module.cluster_identity.ids["id-${local.name}-control-plane"]
  kubelet_identity = {
    client_id                 = module.cluster_identity.client_ids["id-${local.name}-kubelet"]
    object_id                 = module.cluster_identity.principal_ids["id-${local.name}-kubelet"]
    user_assigned_identity_id = module.cluster_identity.ids["id-${local.name}-kubelet"]
  }

  private_cluster_enabled = true
  private_dns_zone_id     = "System"

  vnet_subnet_id = module.network.subnet_ids[local.nodes_subnet]
  network_policy = "cilium"
  pod_cidr       = "192.168.0.0/16"
  service_cidr   = "172.16.0.0/16"
  dns_service_ip = "172.16.0.10"
  outbound_type  = local.use_firewall ? "userDefinedRouting" : "loadBalancer"

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"
  maintenance_windows = {
    auto_upgrade = { day_of_week = "Sunday", start_time = "01:00", duration = 4 }
    node_os      = { day_of_week = "Saturday", start_time = "01:00", duration = 4 }
  }

  system_node_pool = {
    vm_size   = "Standard_D4ds_v5"
    min_count = 3
    max_count = 5
    zones     = ["1", "2", "3"]
  }

  user_node_pools = {
    apps = {
      vm_size     = "Standard_D4ds_v5"
      min_count   = 3
      max_count   = 12
      node_labels = { "workload-class" = "general" }
    }
  }

  log_analytics_workspace_id         = module.log_analytics.id
  container_insights_enabled         = true
  defender_enabled                   = true
  azure_policy_enabled               = true
  key_vault_secrets_provider_enabled = true
  image_cleaner_enabled              = true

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
