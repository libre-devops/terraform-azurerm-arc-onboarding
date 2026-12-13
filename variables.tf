variable "connectivity_resource_ids" {
  description = <<DESC
Azure Arc private link scopes and Arc gateways that machines connect through, when they sit outside
every group in resource_group_ids, keyed by a name of your choosing. Associating a machine with a
private link scope needs Microsoft.HybridCompute/privateLinkScopes/read on the scope, so the service
principal is granted the onboarding role on each of these resources alone, which reads it and
nothing else. One in a listed resource group is covered already and is refused.
DESC
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for k in keys(var.connectivity_resource_ids) : can(regex("^[A-Za-z0-9_-]{1,64}$", k))])
    error_message = "Each connectivity_resource_ids key must be 1 to 64 letters, digits, dashes or underscores."
  }

  validation {
    condition     = alltrue([for id in values(var.connectivity_resource_ids) : can(regex("(?i)^/subscriptions/[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}/resourceGroups/[-\\p{L}\\p{N}_.()]{0,89}[-\\p{L}\\p{N}_()]/providers/Microsoft\\.HybridCompute/(privateLinkScopes|gateways)/[^/]+$", id))])
    error_message = "Each connectivity_resource_ids value must be the resource id of an Azure Arc private link scope (Microsoft.HybridCompute/privateLinkScopes) or Arc gateway (Microsoft.HybridCompute/gateways)."
  }

  validation {
    condition     = length(distinct([for id in values(var.connectivity_resource_ids) : lower(id)])) == length(var.connectivity_resource_ids)
    error_message = "connectivity_resource_ids lists a resource twice (resource ids are compared without regard to case)."
  }

  validation {
    condition     = alltrue([for id in values(var.connectivity_resource_ids) : !anytrue([for rg in values(var.resource_group_ids) : startswith(lower(id), "${lower(rg)}/")])])
    error_message = "A connectivity_resource_ids resource is in a group listed in resource_group_ids, whose onboarding role already reads it: remove it."
  }
}

variable "description" {
  description = "Description of the application and its service principal, as Entra shows it. At most 1,024 characters, Microsoft Graph's limit."
  type        = string
  default     = "Connects servers to Azure Arc. Its client secret is kept in Key Vault and rotated by Terraform."
  nullable    = false

  validation {
    condition     = length(var.description) <= 1024
    error_message = "description must be at most 1,024 characters, Microsoft Graph's limit."
  }
}

variable "display_name" {
  description = "Display name of the application and its service principal, such as sp-arc-onboarding-prd. At most 256 characters, Microsoft Graph's limit."
  type        = string
  nullable    = false

  validation {
    condition     = length(trimspace(var.display_name)) > 0 && trimspace(var.display_name) == var.display_name && length(var.display_name) <= 256
    error_message = "display_name must be 1 to 256 characters with no leading or trailing spaces."
  }
}

variable "key_vault_id" {
  description = <<DESC
Resource id of the Key Vault the client secret is written to. The vault must use the Azure RBAC
permission model for secret_readers to work, and the identity Terraform runs as needs to write
secrets in it (Key Vault Secrets Officer, for example).
DESC
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("(?i)^/subscriptions/[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}/resourceGroups/[-\\p{L}\\p{N}_.()]{0,89}[-\\p{L}\\p{N}_()]/providers/Microsoft\\.KeyVault/vaults/[a-z][a-z0-9-]{1,22}[a-z0-9]$", var.key_vault_id))
    error_message = "key_vault_id must be a Key Vault resource id: /subscriptions/<id>/resourceGroups/<group>/providers/Microsoft.KeyVault/vaults/<name>."
  }
}

variable "notes" {
  description = "Notes on the application for whoever manages it, such as the team that owns it. Null sets none."
  type        = string
  default     = null
}

variable "owner_object_ids" {
  description = <<DESC
Object ids of the users or service principals who own the application and its service principal,
which Microsoft advises should be at least two. The provider makes these the only owners. If the
identity Terraform runs as holds only Application.ReadWrite.OwnedBy, list it here too: otherwise it
is removed as owner when the application is made, and cannot manage the application afterwards.
DESC
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for id in var.owner_object_ids : can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", id))])
    error_message = "Each owner_object_ids entry must be an object id GUID."
  }

  validation {
    condition     = length(distinct([for id in var.owner_object_ids : lower(id)])) == length(var.owner_object_ids)
    error_message = "owner_object_ids lists an owner twice."
  }
}

variable "register_resource_providers" {
  description = <<DESC
Register resource_providers in the subscription the azurerm provider is configured for. azurerm
registers only there: register them in any other subscription of resource_group_ids yourself (the
README shows how). A provider already registered must be imported first, and destroying this
module unregisters them, so leave it false where other workloads use the subscription and prefer
resource_providers_to_register in the azurerm provider block.
DESC
  type        = bool
  default     = false
  nullable    = false
}

variable "resource_group_ids" {
  description = <<DESC
The resource groups machines may join, keyed by a name of your choosing, such as the inventory group
or Hiera level whose servers join it: resource group ids, which may be made in the same apply. The
service principal is granted Azure Connected Machine Onboarding on each, and nothing broader. The
groups may be in any subscription of the tenant.
DESC
  type        = map(string)
  nullable    = false

  validation {
    condition     = length(var.resource_group_ids) > 0
    error_message = "resource_group_ids needs at least one resource group: the identity can onboard nowhere without one."
  }

  validation {
    condition     = alltrue([for k in keys(var.resource_group_ids) : can(regex("^[A-Za-z0-9_-]{1,64}$", k))])
    error_message = "Each resource_group_ids key must be 1 to 64 letters, digits, dashes or underscores."
  }

  validation {
    condition     = alltrue([for id in values(var.resource_group_ids) : can(regex("(?i)^/subscriptions/[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}/resourceGroups/[-\\p{L}\\p{N}_.()]{0,89}[-\\p{L}\\p{N}_()]$", id))])
    error_message = "Each resource_group_ids value must be a resource group id, /subscriptions/<id>/resourceGroups/<name>: a subscription or a resource inside a group would grant more or less than the group."
  }

  validation {
    condition     = length(distinct([for id in values(var.resource_group_ids) : lower(id)])) == length(var.resource_group_ids)
    error_message = "resource_group_ids lists a resource group twice (resource ids are compared without regard to case)."
  }
}

variable "resource_providers" {
  description = <<DESC
The resource providers register_resource_providers registers. Microsoft Learn lists
Microsoft.HybridCompute, Microsoft.GuestConfiguration and Microsoft.HybridConnectivity as needed,
Microsoft.AzureArcData to Arc-enable SQL Server, and Microsoft.Compute for Azure Update Manager and
automatic extension upgrades.
DESC
  type        = list(string)
  default     = ["Microsoft.HybridCompute", "Microsoft.GuestConfiguration", "Microsoft.HybridConnectivity", "Microsoft.AzureArcData"]
  nullable    = false

  validation {
    condition     = alltrue([for rp in var.resource_providers : can(regex("^[A-Za-z][A-Za-z0-9]*(\\.[A-Za-z][A-Za-z0-9]*)+$", rp))])
    error_message = "Each resource_providers entry must be a resource provider namespace, such as Microsoft.HybridCompute."
  }

  validation {
    condition     = length(distinct([for rp in var.resource_providers : lower(rp)])) == length(var.resource_providers)
    error_message = "resource_providers lists a provider twice."
  }
}

variable "secret_content_type" {
  description = "Content type recorded on the Key Vault secret. Key Vault does not act on it; it tells a reader what the value is."
  type        = string
  default     = "text/plain"
  nullable    = false

  validation {
    condition     = length(trimspace(var.secret_content_type)) > 0
    error_message = "secret_content_type must not be empty."
  }
}

variable "secret_name" {
  description = <<DESC
Name of the Key Vault secret that holds the client secret. Each call to the module needs its own
name in a vault. A Puppet server reading it through a Key Vault Hiera backend finds it under
azure_arc::service_principal_secret when it is azure-arc--service-principal-secret.
DESC
  type        = string
  default     = "arc-onboarding-client-secret"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9a-zA-Z-]{1,127}$", var.secret_name))
    error_message = "secret_name must be 1 to 127 letters, digits and dashes, which is what Key Vault allows."
  }
}

variable "secret_readers" {
  description = <<DESC
Principals given Key Vault Secrets User on the secret alone, keyed by a name of your choosing, such
as the managed identity an Ansible control node or Puppet server reads it with. principal_type
(User, Group or ServicePrincipal) is optional, and worth setting for a principal made in the same
apply, which Entra may not have replicated yet. The vault must use the Azure RBAC permission model.
DESC
  type = map(object({
    principal_id   = string
    principal_type = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k in keys(var.secret_readers) : can(regex("^[A-Za-z0-9_-]{1,64}$", k))])
    error_message = "Each secret_readers key must be 1 to 64 letters, digits, dashes or underscores."
  }

  validation {
    condition     = alltrue([for r in values(var.secret_readers) : can(regex("^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$", r.principal_id))])
    error_message = "Each secret_readers principal_id must be an object id GUID."
  }

  validation {
    condition     = alltrue([for r in values(var.secret_readers) : r.principal_type == null || contains(["User", "Group", "ServicePrincipal"], coalesce(r.principal_type, "-"))])
    error_message = "Each secret_readers principal_type must be User, Group or ServicePrincipal, or left unset."
  }

  validation {
    condition     = length(distinct([for r in values(var.secret_readers) : lower(r.principal_id)])) == length(var.secret_readers)
    error_message = "secret_readers names a principal twice: Azure refuses a second identical role assignment."
  }
}

variable "secret_rotation_days" {
  description = <<DESC
Days between client secrets. Once they have passed, the next plan makes a new secret, writes it to
Key Vault as a new version and deletes the old one. Nothing rotates without a plan and apply, so run
the stack on a schedule.
DESC
  type        = number
  default     = 30
  nullable    = false

  validation {
    condition     = var.secret_rotation_days >= 1 && floor(var.secret_rotation_days) == var.secret_rotation_days
    error_message = "secret_rotation_days must be a whole number of at least 1."
  }
}

variable "secret_rotation_trigger" {
  description = "Any value: change it to make a new secret on the next apply without waiting for secret_rotation_days, for example when the secret may have leaked. The new secret starts a new rotation period."
  type        = string
  default     = ""
  nullable    = false
}

variable "secret_tags" {
  description = "Tags on the Key Vault secret."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "secret_validity_days" {
  description = <<DESC
Days each client secret is valid for, from the day it is made. It must be longer than
secret_rotation_days, so a secret is still valid until the first apply after its rotation date: the
difference is how long the stack may go without an apply. Microsoft recommends less than a year, and
Entra allows at most two.
DESC
  type        = number
  default     = 90
  nullable    = false

  validation {
    condition     = floor(var.secret_validity_days) == var.secret_validity_days && var.secret_validity_days <= 730
    error_message = "secret_validity_days must be a whole number of at most 730 (two years, the longest Entra allows a client secret)."
  }

  validation {
    condition     = var.secret_validity_days > var.secret_rotation_days
    error_message = "secret_validity_days must be longer than secret_rotation_days, or the secret expires before the apply that would replace it."
  }
}

variable "service_management_reference" {
  description = "Reference to the application in a service or asset management database, which some tenants require of every app registration. Null sets none."
  type        = string
  default     = null
}

variable "timeouts" {
  description = "Timeouts for each kind of resource the module manages, as Go durations such as 5m. Unset keys use the provider's defaults."
  type = object({
    application = optional(object({
      create = optional(string)
      delete = optional(string)
      read   = optional(string)
      update = optional(string)
    }), {})
    application_password = optional(object({
      create = optional(string)
      delete = optional(string)
      read   = optional(string)
      update = optional(string)
    }), {})
    key_vault_secret = optional(object({
      create = optional(string)
      delete = optional(string)
      read   = optional(string)
      update = optional(string)
    }), {})
    resource_provider_registration = optional(object({
      create = optional(string)
      delete = optional(string)
      read   = optional(string)
      update = optional(string)
    }), {})
    role_assignment = optional(object({
      create = optional(string)
      delete = optional(string)
      read   = optional(string)
      update = optional(string)
    }), {})
    service_principal = optional(object({
      create = optional(string)
      delete = optional(string)
      read   = optional(string)
      update = optional(string)
    }), {})
  })
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for value in flatten([for kind in values(var.timeouts) : values(kind)]) :
      value == null || can(regex("^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$", value))
    ])
    error_message = "Each timeout must be a Go duration, such as 30s, 5m or 1h30m."
  }
}
