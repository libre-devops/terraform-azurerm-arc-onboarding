provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default. The vault needs Microsoft.KeyVault, and
  # machines need the Arc providers in the subscription they join. Registering them here, rather than
  # with the module's register_resource_providers, never unregisters them.
  resource_providers_to_register = [
    "Microsoft.KeyVault",
    "Microsoft.HybridCompute",
    "Microsoft.GuestConfiguration",
    "Microsoft.HybridConnectivity",
  ]

  storage_use_azuread = true
  use_oidc            = true
}

provider "azuread" {
  use_oidc = true
}
