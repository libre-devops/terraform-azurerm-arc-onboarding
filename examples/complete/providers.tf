provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default. The vault needs Microsoft.KeyVault and the
  # control node's identity Microsoft.ManagedIdentity. The Arc providers are left to the module's
  # register_resource_providers here; azurerm refuses to manage one that this list registers.
  resource_providers_to_register = ["Microsoft.KeyVault", "Microsoft.ManagedIdentity"]

  storage_use_azuread = true
  use_oidc            = true
}

provider "azuread" {
  use_oidc = true
}
