# The identity servers sign in with to connect to Azure Arc: an application with no API, no redirect
# URIs and no API permissions, so its only access is the Azure roles granted below. Single tenant,
# as Arc onboarding needs nothing else.
resource "azuread_application" "this" {
  display_name                   = var.display_name
  description                    = var.description
  notes                          = var.notes
  service_management_reference   = var.service_management_reference
  owners                         = var.owner_object_ids
  sign_in_audience               = "AzureADMyOrg"
  prevent_duplicate_names        = true
  device_only_auth_enabled       = false
  fallback_public_client_enabled = false
  oauth2_post_response_required  = false

  timeouts {
    create = var.timeouts.application.create
    delete = var.timeouts.application.delete
    read   = var.timeouts.application.read
    update = var.timeouts.application.update
  }
}

# Nobody signs in to the application and it exposes no API, so requiring an assignment blocks any
# user or app from getting a token for it. The service principal's own tokens, for Azure Resource
# Manager, are not affected.
resource "azuread_service_principal" "this" {
  client_id                    = azuread_application.this.client_id
  description                  = var.description
  notes                        = var.notes
  owners                       = var.owner_object_ids
  account_enabled              = true
  app_role_assignment_required = true
  use_existing                 = false

  timeouts {
    create = var.timeouts.service_principal.create
    delete = var.timeouts.service_principal.delete
    read   = var.timeouts.service_principal.read
    update = var.timeouts.service_principal.update
  }
}

# The rotation clock. Once secret_rotation_days have passed, the next plan replaces it, and the
# secret, its Key Vault version and its end date follow. secret_rotation_trigger rotates sooner.
resource "time_rotating" "this" {
  rotation_days = var.secret_rotation_days

  triggers = {
    rotation_trigger = var.secret_rotation_trigger
  }
}

# The client secret. Made before the old one is deleted, so Key Vault holds the new value before the
# old one stops working. Its value is in Terraform state: see the README.
resource "azuread_application_password" "this" {
  application_id = azuread_application.this.id
  display_name   = "arc-onboarding-${formatdate("YYYYMMDD", time_rotating.this.rfc3339)}"
  end_date       = timeadd(time_rotating.this.rfc3339, "${local.secret_validity_hours}h")

  rotate_when_changed = {
    rotation = time_rotating.this.id
  }

  timeouts {
    create = var.timeouts.application_password.create
    delete = var.timeouts.application_password.delete
    read   = var.timeouts.application_password.read
    update = var.timeouts.application_password.update
  }

  lifecycle {
    create_before_destroy = true
  }
}

# The secret in Key Vault, where Ansible and Puppet read it. A rotation writes a new version under
# the same name. Its expiry and not-before dates are the client secret's own, so the vault shows
# when it stops working.
resource "azurerm_key_vault_secret" "this" {
  key_vault_id    = var.key_vault_id
  name            = var.secret_name
  value           = azuread_application_password.this.value
  content_type    = var.secret_content_type
  expiration_date = azuread_application_password.this.end_date
  not_before_date = azuread_application_password.this.start_date
  tags            = var.secret_tags

  timeouts {
    create = var.timeouts.key_vault_secret.create
    delete = var.timeouts.key_vault_secret.delete
    read   = var.timeouts.key_vault_secret.read
    update = var.timeouts.key_vault_secret.update
  }
}

# Azure Connected Machine Onboarding on each resource group machines may join, and nowhere broader.
# The role creates and updates machines; it cannot delete them.
resource "azurerm_role_assignment" "onboarding" {
  for_each = var.resource_group_ids

  scope                            = each.value
  role_definition_id               = "/subscriptions/${local.resource_group_subscription_ids[each.key]}/providers/Microsoft.Authorization/roleDefinitions/${local.onboarding_role_id}"
  principal_id                     = azuread_service_principal.this.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
  description                      = "Lets ${var.display_name} connect machines to Azure Arc in this resource group."

  timeouts {
    create = var.timeouts.role_assignment.create
    delete = var.timeouts.role_assignment.delete
    read   = var.timeouts.role_assignment.read
    update = var.timeouts.role_assignment.update
  }
}

# The same role on each private link scope or gateway outside those groups, where it only reads the
# resource as a machine is associated with it.
resource "azurerm_role_assignment" "connectivity" {
  for_each = var.connectivity_resource_ids

  scope                            = each.value
  role_definition_id               = "/subscriptions/${local.connectivity_subscription_ids[each.key]}/providers/Microsoft.Authorization/roleDefinitions/${local.onboarding_role_id}"
  principal_id                     = azuread_service_principal.this.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
  description                      = "Lets ${var.display_name} read this Azure Arc private link scope or gateway as it connects machines."

  timeouts {
    create = var.timeouts.role_assignment.create
    delete = var.timeouts.role_assignment.delete
    read   = var.timeouts.role_assignment.read
    update = var.timeouts.role_assignment.update
  }
}

# Key Vault Secrets User on the one secret, for the principals that read it, such as the identity an
# Ansible control node or a Puppet server uses.
resource "azurerm_role_assignment" "secret_reader" {
  for_each = var.secret_readers

  scope                            = azurerm_key_vault_secret.this.resource_versionless_id
  role_definition_id               = "/subscriptions/${local.key_vault_subscription_id}/providers/Microsoft.Authorization/roleDefinitions/${local.secrets_user_role_id}"
  principal_id                     = each.value.principal_id
  principal_type                   = each.value.principal_type
  skip_service_principal_aad_check = each.value.principal_type == "ServicePrincipal"
  description                      = "Lets this principal read the Azure Arc onboarding secret of ${var.display_name}."

  timeouts {
    create = var.timeouts.role_assignment.create
    delete = var.timeouts.role_assignment.delete
    read   = var.timeouts.role_assignment.read
    update = var.timeouts.role_assignment.update
  }
}

# The subscription the azurerm provider is configured for, the only one it can register resource
# providers in. Read only when registering.
data "azurerm_client_config" "current" {
  count = var.register_resource_providers ? 1 : 0
}

# The resource providers Arc needs, registered in that subscription when asked. azurerm refuses one
# that is already registered until it is imported, and unregisters each one on destroy.
resource "azurerm_resource_provider_registration" "this" {
  for_each = var.register_resource_providers ? toset(var.resource_providers) : toset([])

  name = each.key

  timeouts {
    create = var.timeouts.resource_provider_registration.create
    delete = var.timeouts.resource_provider_registration.delete
    read   = var.timeouts.resource_provider_registration.read
    update = var.timeouts.resource_provider_registration.update
  }
}
