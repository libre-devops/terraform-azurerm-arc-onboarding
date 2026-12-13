<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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

# Minimal example

The smallest useful call: an onboarding identity allowed to connect machines to Azure Arc in one
resource group, with its client secret in a new vault under the defaults (rotated every 30 days,
valid for 90). The vault uses Azure RBAC and lets in only the runner's public IP; the identity
Terraform runs as gets Key Vault Secrets Officer on it to write the secret, and is listed as the
application's owner. Purge protection is off only so the example can be torn down.

Needs, for the identity Terraform runs as: the right to register applications, Owner or User Access
Administrator on the subscription (to grant the roles), and Microsoft.KeyVault and the Arc resource
providers registrable in the subscription.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
| [time_sleep.key_vault_access](https://registry.terraform.io/providers/hashicorp/time/latest/docs/resources/sleep) | resource |
| [azurerm_client_config.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/client_config) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ansible_variables"></a> [ansible\_variables](#output\_ansible\_variables) | The libre\_devops.azure\_arc role's sign-in variables, the secret as a Key Vault lookup. |
| <a name="output_client_id"></a> [client\_id](#output\_client\_id) | Application (client) id of the onboarding service principal. |
| <a name="output_key_vault_uri"></a> [key\_vault\_uri](#output\_key\_vault\_uri) | URI of the vault holding the secret. |
| <a name="output_puppet_hiera_data"></a> [puppet\_hiera\_data](#output\_puppet\_hiera\_data) | The azure\_arc class's sign-in parameters as Hiera keys. |
| <a name="output_secret_name"></a> [secret\_name](#output\_secret\_name) | Name of the Key Vault secret holding the client secret. |
| <a name="output_tenant_id"></a> [tenant\_id](#output\_tenant\_id) | Tenant id of the onboarding service principal. |
<!-- END_TF_DOCS -->
