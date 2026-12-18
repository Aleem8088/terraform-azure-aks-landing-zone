terraform {
  required_version = ">= 1.11.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  # Partial configuration: the storage account details live in backend.hcl
  # (see backend.hcl.example and docs/bootstrap-state.md). Auth is Entra ID
  # only; the storage account has shared keys disabled.
  backend "azurerm" {
    key              = "aks-landing-zone/prod.tfstate"
    use_azuread_auth = true
  }
}
