<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Every input: two resource groups keyed by the inventory group whose servers join each, an optional
Azure Arc private link scope outside them (`private_link_scope_id`), a fortnightly rotation with a
45-day secret, a secret named `azure-arc--service-principal-secret` so a Puppet Key Vault Hiera
backend finds it under `azure_arc::service_principal_secret`, a user-assigned identity standing in
for an Ansible control node as the secret's reader, timeouts, and resource provider registration
when `register_resource_providers` is true (leave it off where the providers are registered
already: see the module README).

Needs the same permissions as the minimal example, with `register/action` on the subscription if
the resource providers are registered.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azuread"></a> [azuread](#requirement\_azuread) | >= 3.0.0, < 4.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |
| <a name="requirement_time"></a> [time](#requirement\_time) | >= 0.9.0, < 1.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |
| <a name="provider_time"></a> [time](#provider\_time) | >= 0.9.0, < 1.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_arc_onboarding"></a> [arc\_onboarding](#module\_arc\_onboarding) | ../../ | n/a |
| <a name="module_keyvault"></a> [keyvault](#module\_keyvault) | libre-devops/keyvault/azurerm | ~> 5.0 |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_runner_ip"></a> [runner\_ip](#module\_runner\_ip) | libre-devops/get-ip-address/external | ~> 4.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_role_assignment.terraform_writes_secrets](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_user_assigned_identity.ansible](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/user_assigned_identity) | resource |
| [time_sleep.key_vault_access](https://registry.terraform.io/providers/hashicorp/time/latest/docs/resources/sleep) | resource |
| [azurerm_client_config.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/client_config) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_private_link_scope_id"></a> [private\_link\_scope\_id](#input\_private\_link\_scope\_id) | Resource id of an Azure Arc private link scope outside the example's groups, for the onboarding identity to read. Null grants none. | `string` | `null` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_register_resource_providers"></a> [register\_resource\_providers](#input\_register\_resource\_providers) | Register the Arc resource providers in the subscription with the module. Leave false where they are registered already, which azurerm would refuse until they are imported. | `bool` | `false` | no |
| <a name="input_secret_rotation_trigger"></a> [secret\_rotation\_trigger](#input\_secret\_rotation\_trigger) | Change to make a new client secret on the next apply. | `string` | `""` | no |
| <a name="input_service_management_reference"></a> [service\_management\_reference](#input\_service\_management\_reference) | Reference to the application in a service or asset management database. Null sets none. | `string` | `null` | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ansible_variables"></a> [ansible\_variables](#output\_ansible\_variables) | The libre\_devops.azure\_arc role's sign-in variables, the secret as a Key Vault lookup. |
| <a name="output_client_id"></a> [client\_id](#output\_client\_id) | Application (client) id of the onboarding service principal. |
| <a name="output_key_vault_name"></a> [key\_vault\_name](#output\_key\_vault\_name) | Name of the vault holding the secret. |
| <a name="output_onboarding_role_assignment_ids"></a> [onboarding\_role\_assignment\_ids](#output\_onboarding\_role\_assignment\_ids) | Each resource group's onboarding role assignment, by inventory group. |
| <a name="output_puppet_hiera_data"></a> [puppet\_hiera\_data](#output\_puppet\_hiera\_data) | The azure\_arc class's sign-in parameters as Hiera keys. |
| <a name="output_secret_expiration_date"></a> [secret\_expiration\_date](#output\_secret\_expiration\_date) | When the current client secret stops working. |
| <a name="output_secret_id"></a> [secret\_id](#output\_secret\_id) | Versionless Key Vault id of the secret. |
| <a name="output_secret_reader_role_assignment_ids"></a> [secret\_reader\_role\_assignment\_ids](#output\_secret\_reader\_role\_assignment\_ids) | The Ansible control node's role assignment on the secret. |
| <a name="output_subscription_ids"></a> [subscription\_ids](#output\_subscription\_ids) | The subscriptions machines can join. |
| <a name="output_tenant_id"></a> [tenant\_id](#output\_tenant\_id) | Tenant id of the onboarding service principal. |
<!-- END_TF_DOCS -->
