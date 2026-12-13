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
