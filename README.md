<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Arc Onboarding

The **identity servers connect to Azure Arc with**: an Entra application and service principal
allowed to onboard machines into the resource groups you name and nowhere else, with a client secret
that Terraform rotates and keeps in Key Vault, where the
[Ansible role](https://github.com/libre-devops/ansible-role-azure-arc) and the
[Puppet module](https://github.com/libre-devops/puppet-azure-arc) read it.

[![CI](https://github.com/libre-devops/terraform-azurerm-arc-onboarding/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-arc-onboarding/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-arc-onboarding?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-arc-onboarding/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-arc-onboarding)](./LICENSE)

---

Microsoft's [onboarding at scale](https://learn.microsoft.com/azure/azure-arc/servers/onboard-service-principal)
uses a service principal that holds **Azure Connected Machine Onboarding** on the resource groups
machines join. This module makes that service principal, grants the role on each group (and, if
machines connect through one outside those groups, on an Arc private link scope or gateway), puts
the client secret in a vault you already have, and lets the principals you name read that one secret.
It can also register the Arc resource providers. Terraform makes the identity; Ansible or Puppet
reads the secret from Key Vault when it connects the servers.

## Usage

```hcl
module "arc_onboarding" {
  source  = "libre-devops/arc-onboarding/azurerm"
  version = "~> 1.0"

  display_name = "sp-contoso-arc-onboarding"
  key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-shared/providers/Microsoft.KeyVault/vaults/kv-contoso-arc"

  # Keyed by a name of your choosing, such as the inventory group or Hiera level whose servers join.
  resource_group_ids = {
    web  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-web"
    data = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-data"
  }

  # Who may read the secret: the Ansible control node's or Puppet Server's managed identity.
  secret_readers = {
    ansible_control_node = {
      principal_id   = "00000000-0000-0000-0000-000000000000"
      principal_type = "ServicePrincipal"
    }
  }

  # With only Application.ReadWrite.OwnedBy, the identity Terraform runs as must be listed.
  owner_object_ids = ["00000000-0000-0000-0000-000000000000"]
}
```

## From Terraform to Ansible and Puppet

The outputs carry everything the Ansible role and the Puppet class need to sign in, except the
secret itself, which no output holds. Each tool reads the secret from Key Vault when it runs.

| Output | Ansible variable | Puppet parameter | `azcmagent connect` |
|--------|------------------|------------------|---------------------|
| `tenant_id` | `azure_arc_tenant_id` | `azure_arc::tenant_id` | `--tenant-id` |
| `client_id` | `azure_arc_service_principal_id` | `azure_arc::service_principal_id` | `--service-principal-id` |
| `secret_name` in `key_vault_name` | `azure_arc_service_principal_secret` (a lookup) | `azure_arc::service_principal_secret` (a Hiera backend) | `--service-principal-secret` |
| `onboarding_targets[group].subscription_id` | `azure_arc_subscription_id` | `azure_arc::subscription_id` | `--subscription-id` |
| `onboarding_targets[group].resource_group` | `azure_arc_resource_group` | `azure_arc::resource_group` | `--resource-group` |

`ansible_variables` and `puppet_hiera_data` give the sign-in rows ready to paste, with
`auth_method` set to `service_principal_secret`, which is both tools' default.

### Ansible

The `azure.azcollection.azure_keyvault_secret` lookup runs on the control node when the play uses
the variable. It signs in with the control node's managed identity, or failing that a service
principal or the Azure CLI (its `auth_source`), so that identity must be in `secret_readers`. With
`terraform output -json ansible_variables` and `onboarding_targets`, a `group_vars/web.yml` reads:

```yaml
azure_arc_tenant_id: 00000000-0000-0000-0000-000000000000
azure_arc_subscription_id: 00000000-0000-0000-0000-000000000000
azure_arc_resource_group: rg-contoso-arc-web
azure_arc_location: uksouth
azure_arc_auth_method: service_principal_secret
azure_arc_service_principal_id: 00000000-0000-0000-0000-000000000000
azure_arc_service_principal_secret: "{{ lookup('azure.azcollection.azure_keyvault_secret', 'arc-onboarding-client-secret', vault_url='https://kv-contoso-arc.vault.azure.net') }}"
```

Give `vault_url` without a trailing slash, as the output does: the lookup adds `/secrets/<name>` to
it.

### Puppet

A Key Vault Hiera backend such as
[`tragiccode-azure_key_vault`](https://forge.puppet.com/modules/tragiccode/azure_key_vault) runs on
the Puppet Server, signs in with its managed identity (or as an Arc-enabled server), and returns the
secret as `Sensitive`. Key Vault names allow only letters, digits and dashes, so the backend looks
up `azure_arc::service_principal_secret` as `azure-arc--service-principal-secret`: set
`secret_name` to that. The server's identity must be in `secret_readers`. In the environment's
`hiera.yaml`:

```yaml
---
version: 5
hierarchy:
  - name: "Azure Key Vault"
    lookup_key: azure_key_vault::lookup
    options:
      vault_name: kv-contoso-arc
      vault_api_version: "2016-10-01"
      metadata_api_version: "2018-04-02"
      key_replacement_token: "-"
      confine_to_keys:
        - "^azure_arc::service_principal_secret$"
  - name: "Per role"
    path: "roles/%{trusted.extensions.pp_role}.yaml"
  - name: "Common"
    path: "common.yaml"
```

and `puppet_hiera_data` with the group's `onboarding_targets` in `roles/web.yaml`:

```yaml
azure_arc::tenant_id: 00000000-0000-0000-0000-000000000000
azure_arc::subscription_id: 00000000-0000-0000-0000-000000000000
azure_arc::resource_group: rg-contoso-arc-web
azure_arc::location: uksouth
azure_arc::auth_method: service_principal_secret
azure_arc::service_principal_id: 00000000-0000-0000-0000-000000000000
```

[libre-devops/puppet-azure-key-vault](https://github.com/libre-devops/puppet-azure-key-vault)
fetches secrets on the machine with its own identity, which a server outside Azure only has once
Arc has connected it, so it cannot fetch the secret that connects it: use a backend on the Puppet
server, such as the one above, for this one.

## Rotation

`time_rotating` makes the secret due for replacement every `secret_rotation_days` (30 by default).
The first apply after that date makes a new client secret, writes it as a new version of the Key
Vault secret, and then deletes the old client secret. Each secret lasts `secret_validity_days` (90
by default) from the day it is made, and the Key Vault secret carries the same expiry, so a missed
apply or two leaves time before anything stops working. To rotate now, after a leak for instance,
change `secret_rotation_trigger`.

Arc uses the service principal only while it connects a machine: a connected machine signs in with
its own managed identity, so a rotation does not touch machines already connected.

## What the plan refuses

All problems in the inputs are reported together, each naming where it was given:

- no resource group; a resource group id that is a subscription, a resource inside a group or
  anything else but a resource group; a group listed twice
- a connectivity resource that is not an Arc private link scope or gateway, one listed twice, or one
  inside a listed group (its onboarding role already reads it)
- a `key_vault_id` that is not a vault, a `secret_name` Key Vault refuses, or an empty content type
- a rotation of less than a day or of part of a day; a secret that lasts part of a day, more than two
  years (the longest Entra allows), or no longer than the rotation, which would let it expire before
  the apply that replaces it
- a reader whose principal id is not a GUID, whose type is not `User`, `Group` or
  `ServicePrincipal`, or who is named twice
- an owner id that is not a GUID or is listed twice; a resource provider that is not a namespace or
  is listed twice
- a map key that is not 1 to 64 letters, digits, dashes or underscores
- a display name with spaces around it or over 256 characters, a description over 1,024, and a
  timeout that is not a Go duration

It warns, without failing, when the secret lasts a year or more (Microsoft recommends less than 12
months), when registering resource providers leaves out one Microsoft lists as needed for Arc, and
when resource groups are in a subscription other than the one the providers are registered in.

## Before you use it

- **The client secret is in Terraform state.** The provider keeps it in plain text in the state of
  `azuread_application_password` and `azurerm_key_vault_secret`, and every rotation writes the new
  one there. Anyone who can read the state can read the secret, so protect the state as you protect
  the vault: a backend encrypted at rest, such as an Azure Storage container reached with Entra ID
  and RBAC rather than shared keys, readable only by whoever runs Terraform, and never committed or
  copied to a laptop. No output holds the secret.
- **The vault must use Azure RBAC.** The readers' role is granted on the one secret, which works only
  on a vault with the RBAC permission model; under access policies it has no effect. The runner,
  and every reader, needs a network path to the vault through its firewall or a private endpoint.
- **Permissions for the identity Terraform runs as:**
  - To make the application: nothing more where users may register applications (the default),
    otherwise the Application Administrator or Cloud Application Administrator role. As a service
    principal, Microsoft Graph's `Application.ReadWrite.OwnedBy` (and list itself in
    `owner_object_ids`) or `Application.ReadWrite.All`.
  - To grant the roles: Owner, User Access Administrator or Role Based Access Control Administrator
    on each resource group and connectivity resource, and on the vault.
  - To write the secret: Key Vault Secrets Officer on the vault.
  - To register resource providers: the `register/action` permission on the subscription, which
    Contributor holds.
- **Rotation happens only on apply.** Nothing changes on the rotation date itself: run the stack on
  a schedule at least as often as `secret_rotation_days`.
- **The service principal cannot remove machines.** Azure Connected Machine Onboarding creates and
  updates Arc machines but cannot delete them, so removing servers with the Ansible role or Puppet
  class (`absent`) also needs Azure Connected Machine Resource Administrator, which this module does
  not grant. Grant it to `service_principal_object_id` where you need it, or disconnect locally only
  (`azure_arc_disconnect_local_only`, `disconnect_local_only`).
- **Microsoft recommends certificates.** Microsoft prefers a certificate to a client secret for an
  application's credential. The module uses a secret because it is the Ansible role's and Puppet
  class's default; keep its lifetime short.
- **The display name must be unique.** The plan fails if another application has the same name.
  Some tenants also require a `service_management_reference` on every application.
- **Role assignments take a few minutes** to reach Azure Resource Manager and Key Vault: an apply
  that makes the identity and then onboards straight away may need a retry.
- **Resource providers.** Each subscription machines join needs Microsoft.HybridCompute,
  Microsoft.GuestConfiguration and Microsoft.HybridConnectivity registered (Microsoft.AzureArcData
  for Arc-enabled SQL Server, Microsoft.Compute for Update Manager and automatic extension upgrades).
  `register_resource_providers` registers `resource_providers` only in the subscription the azurerm
  provider is configured for, and a provider already registered there must be imported first, or the
  apply fails:

  ```hcl
  import {
    for_each = toset(["Microsoft.HybridCompute", "Microsoft.GuestConfiguration", "Microsoft.HybridConnectivity", "Microsoft.AzureArcData"])
    to       = module.arc_onboarding.azurerm_resource_provider_registration.this[each.value]
    id       = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/${each.value}"
  }
  ```

  Destroying the module then unregisters them, which other workloads in a shared subscription may
  rely on, and azurerm refuses one its own `resource_providers_to_register` also lists. Where that
  does not suit, leave `register_resource_providers` off and register them in the provider block, or
  with `az provider register --namespace Microsoft.HybridCompute --subscription <id>`. For a
  resource group in another subscription, register them there with an aliased provider:

  ```hcl
  provider "azurerm" {
    alias           = "development"
    subscription_id = "00000000-0000-0000-0000-000000000001"
    features {}
  }

  resource "azurerm_resource_provider_registration" "development" {
    for_each = toset(module.arc_onboarding.resource_providers)
    provider = azurerm.development
    name     = each.value
  }
  ```

- **Not yet applied to a real tenant.** The plan-time tests prove what the module asks for; they
  cannot prove what Entra and Azure accept. Run the minimal example in a test subscription first,
  and open an issue with anything refused.

## Examples

- [`examples/minimal`](./examples/minimal) - one resource group and a new RBAC vault, with the
  secret's defaults.
- [`examples/complete`](./examples/complete) - two resource groups, an optional private link scope,
  a fortnightly rotation, a secret named for a Puppet Hiera backend, an Ansible control node's
  identity as a reader, and optional resource provider registration.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, and `just docs`. Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| `AVD-AZU-0017` | `azurerm_key_vault_secret.this` | Secret should have an expiry date specified (LOW) | False positive: `expiration_date` is the client secret's own end date, which Trivy cannot resolve without a plan. The tests pin the expiry the module sets. |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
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
| <a name="provider_azuread"></a> [azuread](#provider\_azuread) | >= 3.0.0, < 4.0.0 |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |
| <a name="provider_time"></a> [time](#provider\_time) | >= 0.9.0, < 1.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azuread_application.this](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/application) | resource |
| [azuread_application_password.this](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/application_password) | resource |
| [azuread_service_principal.this](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/service_principal) | resource |
| [azurerm_key_vault_secret.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret) | resource |
| [azurerm_resource_provider_registration.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_provider_registration) | resource |
| [azurerm_role_assignment.connectivity](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.onboarding](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.secret_reader](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [time_rotating.this](https://registry.terraform.io/providers/hashicorp/time/latest/docs/resources/rotating) | resource |
| [azurerm_client_config.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/client_config) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_connectivity_resource_ids"></a> [connectivity\_resource\_ids](#input\_connectivity\_resource\_ids) | Azure Arc private link scopes and Arc gateways that machines connect through, when they sit outside<br/>every group in resource\_group\_ids, keyed by a name of your choosing. Associating a machine with a<br/>private link scope needs Microsoft.HybridCompute/privateLinkScopes/read on the scope, so the service<br/>principal is granted the onboarding role on each of these resources alone, which reads it and<br/>nothing else. One in a listed resource group is covered already and is refused. | `map(string)` | `{}` | no |
| <a name="input_description"></a> [description](#input\_description) | Description of the application and its service principal, as Entra shows it. At most 1,024 characters, Microsoft Graph's limit. | `string` | `"Connects servers to Azure Arc. Its client secret is kept in Key Vault and rotated by Terraform."` | no |
| <a name="input_display_name"></a> [display\_name](#input\_display\_name) | Display name of the application and its service principal, such as sp-arc-onboarding-prd. At most 256 characters, Microsoft Graph's limit. | `string` | n/a | yes |
| <a name="input_key_vault_id"></a> [key\_vault\_id](#input\_key\_vault\_id) | Resource id of the Key Vault the client secret is written to. The vault must use the Azure RBAC<br/>permission model for secret\_readers to work, and the identity Terraform runs as needs to write<br/>secrets in it (Key Vault Secrets Officer, for example). | `string` | n/a | yes |
| <a name="input_notes"></a> [notes](#input\_notes) | Notes on the application for whoever manages it, such as the team that owns it. Null sets none. | `string` | `null` | no |
| <a name="input_owner_object_ids"></a> [owner\_object\_ids](#input\_owner\_object\_ids) | Object ids of the users or service principals who own the application and its service principal,<br/>which Microsoft advises should be at least two. The provider makes these the only owners. If the<br/>identity Terraform runs as holds only Application.ReadWrite.OwnedBy, list it here too: otherwise it<br/>is removed as owner when the application is made, and cannot manage the application afterwards. | `list(string)` | `[]` | no |
| <a name="input_register_resource_providers"></a> [register\_resource\_providers](#input\_register\_resource\_providers) | Register resource\_providers in the subscription the azurerm provider is configured for. azurerm<br/>registers only there: register them in any other subscription of resource\_group\_ids yourself (the<br/>README shows how). A provider already registered must be imported first, and destroying this<br/>module unregisters them, so leave it false where other workloads use the subscription and prefer<br/>resource\_providers\_to\_register in the azurerm provider block. | `bool` | `false` | no |
| <a name="input_resource_group_ids"></a> [resource\_group\_ids](#input\_resource\_group\_ids) | The resource groups machines may join, keyed by a name of your choosing, such as the inventory group<br/>or Hiera level whose servers join it: resource group ids, which may be made in the same apply. The<br/>service principal is granted Azure Connected Machine Onboarding on each, and nothing broader. The<br/>groups may be in any subscription of the tenant. | `map(string)` | n/a | yes |
| <a name="input_resource_providers"></a> [resource\_providers](#input\_resource\_providers) | The resource providers register\_resource\_providers registers. Microsoft Learn lists<br/>Microsoft.HybridCompute, Microsoft.GuestConfiguration and Microsoft.HybridConnectivity as needed,<br/>Microsoft.AzureArcData to Arc-enable SQL Server, and Microsoft.Compute for Azure Update Manager and<br/>automatic extension upgrades. | `list(string)` | <pre>[<br/>  "Microsoft.HybridCompute",<br/>  "Microsoft.GuestConfiguration",<br/>  "Microsoft.HybridConnectivity",<br/>  "Microsoft.AzureArcData"<br/>]</pre> | no |
| <a name="input_secret_content_type"></a> [secret\_content\_type](#input\_secret\_content\_type) | Content type recorded on the Key Vault secret. Key Vault does not act on it; it tells a reader what the value is. | `string` | `"text/plain"` | no |
| <a name="input_secret_name"></a> [secret\_name](#input\_secret\_name) | Name of the Key Vault secret that holds the client secret. Each call to the module needs its own<br/>name in a vault. A Puppet server reading it through a Key Vault Hiera backend finds it under<br/>azure\_arc::service\_principal\_secret when it is azure-arc--service-principal-secret. | `string` | `"arc-onboarding-client-secret"` | no |
| <a name="input_secret_readers"></a> [secret\_readers](#input\_secret\_readers) | Principals given Key Vault Secrets User on the secret alone, keyed by a name of your choosing, such<br/>as the managed identity an Ansible control node or Puppet server reads it with. principal\_type<br/>(User, Group or ServicePrincipal) is optional, and worth setting for a principal made in the same<br/>apply, which Entra may not have replicated yet. The vault must use the Azure RBAC permission model. | <pre>map(object({<br/>    principal_id   = string<br/>    principal_type = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_secret_rotation_days"></a> [secret\_rotation\_days](#input\_secret\_rotation\_days) | Days between client secrets. Once they have passed, the next plan makes a new secret, writes it to<br/>Key Vault as a new version and deletes the old one. Nothing rotates without a plan and apply, so run<br/>the stack on a schedule. | `number` | `30` | no |
| <a name="input_secret_rotation_trigger"></a> [secret\_rotation\_trigger](#input\_secret\_rotation\_trigger) | Any value: change it to make a new secret on the next apply without waiting for secret\_rotation\_days, for example when the secret may have leaked. The new secret starts a new rotation period. | `string` | `""` | no |
| <a name="input_secret_tags"></a> [secret\_tags](#input\_secret\_tags) | Tags on the Key Vault secret. | `map(string)` | `{}` | no |
| <a name="input_secret_validity_days"></a> [secret\_validity\_days](#input\_secret\_validity\_days) | Days each client secret is valid for, from the day it is made. It must be longer than<br/>secret\_rotation\_days, so a secret is still valid until the first apply after its rotation date: the<br/>difference is how long the stack may go without an apply. Microsoft recommends less than a year, and<br/>Entra allows at most two. | `number` | `90` | no |
| <a name="input_service_management_reference"></a> [service\_management\_reference](#input\_service\_management\_reference) | Reference to the application in a service or asset management database, which some tenants require of every app registration. Null sets none. | `string` | `null` | no |
| <a name="input_timeouts"></a> [timeouts](#input\_timeouts) | Timeouts for each kind of resource the module manages, as Go durations such as 5m. Unset keys use the provider's defaults. | <pre>object({<br/>    application = optional(object({<br/>      create = optional(string)<br/>      delete = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>    }), {})<br/>    application_password = optional(object({<br/>      create = optional(string)<br/>      delete = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>    }), {})<br/>    key_vault_secret = optional(object({<br/>      create = optional(string)<br/>      delete = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>    }), {})<br/>    resource_provider_registration = optional(object({<br/>      create = optional(string)<br/>      delete = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>    }), {})<br/>    role_assignment = optional(object({<br/>      create = optional(string)<br/>      delete = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>    }), {})<br/>    service_principal = optional(object({<br/>      create = optional(string)<br/>      delete = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>    }), {})<br/>  })</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ansible_variables"></a> [ansible\_variables](#output\_ansible\_variables) | The libre\_devops.azure\_arc role's sign-in variables, ready for group\_vars. The secret is a lookup that the control node runs against Key Vault when the play runs, never the value. |
| <a name="output_application_object_id"></a> [application\_object\_id](#output\_application\_object\_id) | Object id of the application. |
| <a name="output_client_id"></a> [client\_id](#output\_client\_id) | Application (client) id of the service principal: azure\_arc\_service\_principal\_id for Ansible, azure\_arc::service\_principal\_id for Puppet, --service-principal-id for azcmagent. |
| <a name="output_connectivity_role_assignment_ids"></a> [connectivity\_role\_assignment\_ids](#output\_connectivity\_role\_assignment\_ids) | Map of each connectivity\_resource\_ids key to the id of the onboarding role assignment on that resource. |
| <a name="output_key_vault_name"></a> [key\_vault\_name](#output\_key\_vault\_name) | Name of the Key Vault holding the secret, as a Key Vault Hiera backend's vault\_name takes it. |
| <a name="output_key_vault_uri"></a> [key\_vault\_uri](#output\_key\_vault\_uri) | URI of the Key Vault holding the secret, such as https://kv-contoso-arc.vault.azure.net/. |
| <a name="output_onboarding_role_assignment_ids"></a> [onboarding\_role\_assignment\_ids](#output\_onboarding\_role\_assignment\_ids) | Map of each resource\_group\_ids key to the id of the Azure Connected Machine Onboarding role assignment on that resource group. |
| <a name="output_onboarding_targets"></a> [onboarding\_targets](#output\_onboarding\_targets) | Map of each resource\_group\_ids key to the subscription id and resource group name its machines join: azure\_arc\_subscription\_id and azure\_arc\_resource\_group for Ansible, azure\_arc::subscription\_id and azure\_arc::resource\_group for Puppet. |
| <a name="output_puppet_hiera_data"></a> [puppet\_hiera\_data](#output\_puppet\_hiera\_data) | The azure\_arc class's sign-in parameters as Hiera keys. The secret comes from Key Vault through a Hiera backend: see the README. |
| <a name="output_resource_provider_registration_ids"></a> [resource\_provider\_registration\_ids](#output\_resource\_provider\_registration\_ids) | Map of each resource provider the module registered to its id. Empty unless register\_resource\_providers is true. |
| <a name="output_resource_providers"></a> [resource\_providers](#output\_resource\_providers) | The resource providers machines need in each subscription they join, for registering them in subscriptions the module does not reach. |
| <a name="output_secret_expiration_date"></a> [secret\_expiration\_date](#output\_secret\_expiration\_date) | When the current client secret stops working, in RFC 3339. |
| <a name="output_secret_id"></a> [secret\_id](#output\_secret\_id) | Versionless Key Vault id of the secret, https://<vault>.vault.azure.net/secrets/<name>, which always reads the newest version. |
| <a name="output_secret_name"></a> [secret\_name](#output\_secret\_name) | Name of the Key Vault secret holding the client secret. |
| <a name="output_secret_reader_role_assignment_ids"></a> [secret\_reader\_role\_assignment\_ids](#output\_secret\_reader\_role\_assignment\_ids) | Map of each secret\_readers key to the id of its Key Vault Secrets User role assignment on the secret. |
| <a name="output_secret_resource_id"></a> [secret\_resource\_id](#output\_secret\_resource\_id) | Azure Resource Manager id of the secret, without a version: the scope of the secret readers' role assignments. |
| <a name="output_secret_rotation_date"></a> [secret\_rotation\_date](#output\_secret\_rotation\_date) | When the next plan after it makes a new client secret, in RFC 3339. |
| <a name="output_service_principal_object_id"></a> [service\_principal\_object\_id](#output\_service\_principal\_object\_id) | Object id of the service principal, for granting it anything more, such as Azure Connected Machine Resource Administrator to let a disconnect delete machines. |
| <a name="output_subscription_ids"></a> [subscription\_ids](#output\_subscription\_ids) | The subscriptions of resource\_group\_ids, in lower case: each needs the Arc resource providers registered. |
| <a name="output_tenant_id"></a> [tenant\_id](#output\_tenant\_id) | Tenant id of the service principal: azure\_arc\_tenant\_id for Ansible, azure\_arc::tenant\_id for Puppet, --tenant-id for azcmagent. |
<!-- END_TF_DOCS -->
