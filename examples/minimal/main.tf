locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-arc-001"
  kv_name  = "kv-${var.short}-${var.loc}-${terraform.workspace}-arc"
}

data "azurerm_client_config" "current" {}

# The runner's public IP, allowed through the vault's deny-by-default firewall so Terraform can write
# the secret.
module "runner_ip" {
  source  = "libre-devops/get-ip-address/external"
  version = "~> 4.0"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

# The resource group machines join, which also holds the vault here.
module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# A vault with the RBAC permission model, which the module's secret readers need. purge_protection is
# off only so this example can be torn down; keep it on for a real vault.
module "keyvault" {
  source  = "libre-devops/keyvault/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  key_vaults = {
    (local.kv_name) = {
      purge_protection_enabled = false
      network_acls = {
        default_action = "Deny"
        bypass         = "AzureServices"
        ip_rules       = ["${module.runner_ip.public_ip_address}/32"]
      }
    }
  }
}

# Terraform writes the secret, so the identity it runs as needs Key Vault Secrets Officer on the vault.
resource "azurerm_role_assignment" "terraform_writes_secrets" {
  scope                = module.keyvault.ids[local.kv_name]
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# A new role assignment and firewall rule take a little while to reach the vault's data plane.
resource "time_sleep" "key_vault_access" {
  create_duration = "2m"

  triggers = {
    role = azurerm_role_assignment.terraform_writes_secrets.id
    ip   = module.runner_ip.public_ip_address
  }
}

# The smallest useful call: an onboarding identity for one resource group, its secret in the vault.
# The identity Terraform runs as is listed as an owner, so it can still manage the application if it
# holds only Application.ReadWrite.OwnedBy.
module "arc_onboarding" {
  source = "../../"

  display_name       = "sp-${var.short}-${var.loc}-${terraform.workspace}-arc-onboarding"
  resource_group_ids = { servers = module.rg.ids[local.rg_name] }
  key_vault_id       = module.keyvault.ids[local.kv_name]
  owner_object_ids   = [data.azurerm_client_config.current.object_id]

  depends_on = [time_sleep.key_vault_access]
}
