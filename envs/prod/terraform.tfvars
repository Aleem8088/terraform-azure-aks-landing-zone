# Example values only. The GUID below is a placeholder, not a real group.
# Replace it with your own cluster-admin group before planning against Azure.

location = "westeurope"

admin_group_object_ids = ["00000000-0000-0000-0000-000000000000"]

# Uncomment to attach to an existing hub and send egress through its firewall.
# hub_peering = {
#   remote_virtual_network_id = "/subscriptions/<hub-subscription-id>/resourceGroups/<hub-rg>/providers/Microsoft.Network/virtualNetworks/<hub-vnet>"
# }
# egress_firewall_private_ip = "10.0.1.4"
# dns_servers                = ["10.0.2.4"]

workload_identities = {
  sampleapp = {
    namespace                = "sample-app"
    service_account          = "sample-app"
    key_vault_secrets_reader = true
  }
}

tags = {
  owner       = "platform-team"
  cost-center = "example"
}
