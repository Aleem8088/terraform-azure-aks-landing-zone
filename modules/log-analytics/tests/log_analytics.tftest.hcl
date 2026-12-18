mock_provider "azurerm" {
  source = "../../tests/mocks"
}

variables {
  name                = "log-test"
  location            = "westeurope"
  resource_group_name = "rg-test"
}

run "defaults" {
  command = plan

  assert {
    condition     = azurerm_log_analytics_workspace.this.sku == "PerGB2018" && azurerm_log_analytics_workspace.this.retention_in_days == 30
    error_message = "Pay-as-you-go with 30 days retention by default."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this.daily_quota_gb == -1
    error_message = "No daily cap by default."
  }
}

run "commitment_tier" {
  command = plan

  variables {
    sku                                = "CapacityReservation"
    reservation_capacity_in_gb_per_day = 100
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this.reservation_capacity_in_gb_per_day == 100
    error_message = "Commitment tier should be passed through."
  }
}

run "retention_below_minimum_is_rejected" {
  command = plan

  variables {
    retention_in_days = 7
  }

  expect_failures = [var.retention_in_days]
}

run "capacity_reservation_needs_tier" {
  command = plan

  variables {
    sku = "CapacityReservation"
  }

  expect_failures = [var.reservation_capacity_in_gb_per_day]
}

run "tier_without_capacity_reservation_is_rejected" {
  command = plan

  variables {
    reservation_capacity_in_gb_per_day = 100
  }

  expect_failures = [var.reservation_capacity_in_gb_per_day]
}

run "legacy_sku_is_rejected" {
  command = plan

  variables {
    sku = "PerNode"
  }

  expect_failures = [var.sku]
}
