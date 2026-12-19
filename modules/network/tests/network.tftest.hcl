mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  name                = "vnet-test"
  location            = "westeurope"
  resource_group_name = "rg-test"
  address_space       = ["10.20.0.0/16"]

  subnets = {
    snet-aks-nodes = {
      address_prefix = "10.20.0.0/22"
    }
    snet-private-endpoints = {
      address_prefix = "10.20.4.0/24"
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
        },
        {
          name                       = "allow-some-ports"
          priority                   = 110
          direction                  = "Inbound"
          access                     = "Allow"
          protocol                   = "Tcp"
          source_address_prefix      = "VirtualNetwork"
          destination_address_prefix = "*"
          destination_port_ranges    = ["8443", "9443"]
        },
      ]
    }
  }
}

run "standalone_spoke" {
  command = plan

  assert {
    condition     = length(azurerm_subnet.this) == 2 && length(azurerm_network_security_group.this) == 2 && length(azurerm_subnet_network_security_group_association.this) == 2
    error_message = "Every subnet needs its own NSG and association."
  }

  assert {
    condition     = azurerm_subnet.this["snet-aks-nodes"].default_outbound_access_enabled == false
    error_message = "Default outbound access must be off unless asked for."
  }

  assert {
    condition     = azurerm_network_security_rule.this["snet-private-endpoints/allow-https-from-vnet"].destination_port_range == "443"
    error_message = "A single port goes to destination_port_range."
  }

  assert {
    condition     = toset(azurerm_network_security_rule.this["snet-private-endpoints/allow-some-ports"].destination_port_ranges) == toset(["8443", "9443"])
    error_message = "Multiple ports go to destination_port_ranges."
  }

  assert {
    condition     = length(azurerm_route_table.egress) == 0 && length(azurerm_virtual_network_peering.to_hub) == 0
    error_message = "No route table or peering without a firewall or hub."
  }
}

run "hub_spoke_with_firewall_egress" {
  command = plan

  variables {
    egress_firewall_private_ip = "10.0.1.4"
    dns_servers                = ["10.0.2.4"]
    hub_peering = {
      remote_virtual_network_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-hub/providers/Microsoft.Network/virtualNetworks/vnet-hub"
    }
    private_dns_zones = ["privatelink.azurecr.io", "privatelink.vaultcore.azure.net"]
    subnets = {
      snet-aks-nodes = {
        address_prefix         = "10.20.0.0/22"
        route_through_firewall = true
      }
      snet-private-endpoints = {
        address_prefix = "10.20.4.0/24"
      }
    }
  }

  assert {
    condition     = one(azurerm_route_table.egress[0].route).next_hop_in_ip_address == "10.0.1.4" && one(azurerm_route_table.egress[0].route).address_prefix == "0.0.0.0/0"
    error_message = "Default route must point at the firewall."
  }

  assert {
    condition     = azurerm_route_table.egress[0].bgp_route_propagation_enabled == false
    error_message = "BGP propagation must be off so on-prem routes cannot bypass the firewall."
  }

  assert {
    condition     = toset(azurerm_virtual_network.this.dns_servers) == toset(["10.0.2.4"])
    error_message = "Custom DNS servers must be set on the VNet."
  }

  assert {
    condition     = toset(keys(azurerm_subnet_route_table_association.egress)) == toset(["snet-aks-nodes"])
    error_message = "Only subnets that opt in are routed through the firewall."
  }

  assert {
    condition     = azurerm_virtual_network_peering.to_hub[0].allow_forwarded_traffic && !azurerm_virtual_network_peering.to_hub[0].use_remote_gateways
    error_message = "Peering should allow forwarded traffic and not use remote gateways by default."
  }

  assert {
    condition     = length(azurerm_private_dns_zone.this) == 2 && length(azurerm_private_dns_zone_virtual_network_link.this) == 2
    error_message = "Each private DNS zone needs a VNet link."
  }

  assert {
    condition     = azurerm_private_dns_zone_virtual_network_link.this["privatelink.azurecr.io"].registration_enabled == false
    error_message = "Auto-registration must be off for privatelink zones."
  }
}

run "firewall_route_without_ip_is_rejected" {
  command = plan

  variables {
    subnets = {
      snet-aks-nodes = {
        address_prefix         = "10.20.0.0/22"
        route_through_firewall = true
      }
    }
  }

  expect_failures = [var.subnets]
}

run "subnet_outside_address_space_is_rejected" {
  command = plan

  variables {
    subnets = {
      snet-aks-nodes = { address_prefix = "10.99.0.0/24" }
    }
  }

  expect_failures = [var.subnets]
}

run "overlapping_subnets_are_rejected" {
  command = plan

  variables {
    subnets = {
      a = { address_prefix = "10.20.0.0/22" }
      b = { address_prefix = "10.20.2.0/24" }
    }
  }

  expect_failures = [var.subnets]
}

run "ssh_from_internet_is_rejected" {
  command = plan

  variables {
    subnets = {
      snet-aks-nodes = {
        address_prefix = "10.20.0.0/22"
        nsg_rules = [{
          name                       = "allow-ssh"
          priority                   = 100
          direction                  = "Inbound"
          access                     = "Allow"
          protocol                   = "Tcp"
          source_address_prefix      = "Internet"
          destination_address_prefix = "*"
          destination_port_ranges    = ["22"]
        }]
      }
    }
  }

  expect_failures = [var.subnets]
}

run "duplicate_rule_priority_is_rejected" {
  command = plan

  variables {
    subnets = {
      snet-aks-nodes = {
        address_prefix = "10.20.0.0/22"
        nsg_rules = [
          {
            name                       = "one"
            priority                   = 100
            direction                  = "Inbound"
            access                     = "Allow"
            protocol                   = "Tcp"
            source_address_prefix      = "VirtualNetwork"
            destination_address_prefix = "*"
            destination_port_ranges    = ["443"]
          },
          {
            name                       = "two"
            priority                   = 100
            direction                  = "Inbound"
            access                     = "Allow"
            protocol                   = "Tcp"
            source_address_prefix      = "VirtualNetwork"
            destination_address_prefix = "*"
            destination_port_ranges    = ["8443"]
          },
        ]
      }
    }
  }

  expect_failures = [var.subnets]
}

run "bad_hub_id_is_rejected" {
  command = plan

  variables {
    hub_peering = {
      remote_virtual_network_id = "vnet-hub"
    }
  }

  expect_failures = [var.hub_peering]
}

run "ipv6_or_garbage_address_space_is_rejected" {
  command = plan

  variables {
    address_space = ["not-a-cidr"]
  }

  expect_failures = [var.address_space, var.subnets]
}
