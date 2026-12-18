# Example values only. The GUID is a placeholder and 203.0.113.0/24 is the
# TEST-NET-3 documentation range (RFC 5737). Replace both before planning
# against Azure.

location = "westeurope"

admin_group_object_ids = ["00000000-0000-0000-0000-000000000000"]

api_server_authorized_ip_ranges = ["203.0.113.0/24"]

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
