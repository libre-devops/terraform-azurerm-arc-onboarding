locals {
  location = lookup(var.regions, var.loc, "uksouth")
  tags     = merge(module.tags.tags, { Application = "terraform-azurerm-arc-onboarding" })

  # One group for the vault and the Ansible control node's identity, and two that machines join,
  # keyed by the inventory group whose servers join each.
  shared_rg_name = "rg-${var.short}-${var.loc}-${terraform.workspace}-arc-002"
  server_rg_names = {
    web  = "rg-${var.short}-${var.loc}-${terraform.workspace}-arc-003"
    data = "rg-${var.short}-${var.loc}-${terraform.workspace}-arc-004"
  }
  kv_name = "kv-${var.short}-${var.loc}-${terraform.workspace}-arc2"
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

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = concat(
    [{ name = local.shared_rg_name, location = local.location, tags = local.tags }],
    [for name in values(local.server_rg_names) : { name = name, location = local.location, tags = local.tags }],
  )
}

# A vault with the RBAC permission model, which secret readers need. purge_protection is off only so
# this example can be torn down; keep it on for a real vault.
module "keyvault" {
  source  = "libre-devops/keyvault/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.shared_rg_name]
  location          = local.location
  tags              = local.tags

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

# Stands in for the managed identity of an Ansible control node, an Azure VM or AWX on AKS, which
# reads the secret when the play runs.
resource "azurerm_user_assigned_identity" "ansible" {
  name                = "id-${var.short}-${var.loc}-${terraform.workspace}-ansible"
  location            = local.location
  resource_group_name = module.rg.names[local.shared_rg_name]
  tags                = local.tags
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

# Every input: two resource groups, an optional private link scope, a fortnightly rotation, a secret
# named so a Puppet Key Vault Hiera backend finds it under azure_arc::service_principal_secret, the
# Ansible control node's identity as a reader, and the resource providers registered on request.
module "arc_onboarding" {
  source = "../../"

  display_name                 = "sp-${var.short}-${var.loc}-${terraform.workspace}-arc-onboarding-cmp"
  description                  = "Connects the example's servers to Azure Arc. Its client secret is kept in Key Vault and rotated by Terraform."
  notes                        = "Example from terraform-azurerm-arc-onboarding. Contact: platform@example.com."
  service_management_reference = var.service_management_reference
  owner_object_ids             = [data.azurerm_client_config.current.object_id]

  resource_group_ids        = { for group, name in local.server_rg_names : group => module.rg.ids[name] }
  connectivity_resource_ids = var.private_link_scope_id == null ? {} : { private_link_scope = var.private_link_scope_id }

  key_vault_id            = module.keyvault.ids[local.kv_name]
  secret_name             = "azure-arc--service-principal-secret"
  secret_content_type     = "text/plain"
  secret_tags             = local.tags
  secret_rotation_days    = 14
  secret_validity_days    = 45
  secret_rotation_trigger = var.secret_rotation_trigger

  secret_readers = {
    ansible_control_node = {
      principal_id   = azurerm_user_assigned_identity.ansible.principal_id
      principal_type = "ServicePrincipal"
    }
  }

  register_resource_providers = var.register_resource_providers
  resource_providers = [
    "Microsoft.HybridCompute",
    "Microsoft.GuestConfiguration",
    "Microsoft.HybridConnectivity",
    "Microsoft.AzureArcData",
    "Microsoft.Compute",
  ]

  timeouts = {
    key_vault_secret = { create = "10m", update = "10m" }
    role_assignment  = { create = "10m", delete = "10m" }
  }

  depends_on = [time_sleep.key_vault_access]
}
