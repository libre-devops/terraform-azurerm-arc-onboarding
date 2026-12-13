# Tests with mocked azuread, azurerm and time providers: no cloud, no credentials, no real clock. The
# rotation clock is pinned to 2026-12-13, so every date the module works out is known. They pin the
# identity the module makes, where its roles reach and no further, how the secret rotates and lands
# in Key Vault, the optional grants and registrations, the warnings, and every input the plan refuses.

mock_provider "azuread" {
  mock_resource "azuread_application" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-000000000011"
      client_id = "00000000-0000-0000-0000-000000000010"
      object_id = "00000000-0000-0000-0000-000000000011"
    }
  }

  mock_resource "azuread_service_principal" {
    defaults = {
      object_id             = "00000000-0000-0000-0000-000000000012"
      application_tenant_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "azuread_application_password" {
    defaults = {
      key_id     = "00000000-0000-0000-0000-000000000013"
      start_date = "2026-12-13T00:00:00Z"
      value      = "mock-client-secret"
    }
  }
}

mock_provider "azurerm" {
  mock_resource "azurerm_key_vault_secret" {
    defaults = {
      versionless_id          = "https://kv-contoso-arc.vault.azure.net/secrets/arc-onboarding-client-secret"
      resource_versionless_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-shared/providers/Microsoft.KeyVault/vaults/kv-contoso-arc/secrets/arc-onboarding-client-secret"
    }
  }

  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
    }
  }
}

mock_provider "time" {}

override_resource {
  target = time_rotating.this
  values = {
    id               = "2026-12-13T00:00:00Z"
    rfc3339          = "2026-12-13T00:00:00Z"
    rotation_rfc3339 = "2027-01-12T00:00:00Z"
  }
}

variables {
  display_name       = "sp-contoso-arc-onboarding"
  key_vault_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-shared/providers/Microsoft.KeyVault/vaults/kv-contoso-arc"
  resource_group_ids = { production = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-prd" }
}

run "defaults_make_a_single_tenant_identity" {
  command = apply

  assert {
    condition     = azuread_application.this.display_name == "sp-contoso-arc-onboarding" && azuread_application.this.sign_in_audience == "AzureADMyOrg"
    error_message = "The application should take the display name and be single tenant."
  }

  assert {
    condition     = azuread_application.this.prevent_duplicate_names && !azuread_application.this.fallback_public_client_enabled && !azuread_application.this.device_only_auth_enabled
    error_message = "The application should refuse a duplicate name and be a confidential client only."
  }

  assert {
    condition     = azuread_service_principal.this.client_id == azuread_application.this.client_id && azuread_service_principal.this.app_role_assignment_required && azuread_service_principal.this.account_enabled
    error_message = "The service principal should belong to the application, be enabled, and require an assignment for anyone to sign in to it."
  }

  assert {
    condition     = length(azuread_application.this.owners) == 0 && length(azuread_service_principal.this.owners) == 0
    error_message = "No owners should be added when none are given."
  }

  assert {
    condition     = length(azurerm_role_assignment.secret_reader) == 0 && length(azurerm_resource_provider_registration.this) == 0 && length(data.azurerm_client_config.current) == 0
    error_message = "With nothing optional asked for, no reader should be granted and no resource provider registered or looked up."
  }
}

run "defaults_rotate_monthly_and_expire_after_ninety_days" {
  command = apply

  assert {
    condition     = time_rotating.this.rotation_days == 30
    error_message = "The secret should rotate every 30 days by default."
  }

  assert {
    condition     = azuread_application_password.this.end_date == "2027-03-13T00:00:00Z"
    error_message = "The secret should be valid for 90 days from the rotation's base time."
  }

  assert {
    condition     = azuread_application_password.this.rotate_when_changed.rotation == time_rotating.this.id
    error_message = "The secret should be replaced whenever the rotation clock is."
  }

  assert {
    condition     = azuread_application_password.this.display_name == "arc-onboarding-20261213" && azuread_application_password.this.application_id == azuread_application.this.id
    error_message = "The secret should belong to the application and be named for the day it was made."
  }

  assert {
    condition     = output.secret_expiration_date == "2027-03-13T00:00:00Z" && output.secret_rotation_date == "2027-01-12T00:00:00Z"
    error_message = "The outputs should give the secret's end date and the next rotation date."
  }
}

run "defaults_write_the_secret_to_key_vault" {
  command = apply

  assert {
    condition     = azurerm_key_vault_secret.this.key_vault_id == var.key_vault_id && azurerm_key_vault_secret.this.name == "arc-onboarding-client-secret"
    error_message = "The secret should go to the vault given, under the default name."
  }

  assert {
    condition     = azurerm_key_vault_secret.this.value == azuread_application_password.this.value
    error_message = "The vault should hold the client secret's value."
  }

  assert {
    condition     = azurerm_key_vault_secret.this.content_type == "text/plain" && azurerm_key_vault_secret.this.expiration_date == "2027-03-13T00:00:00Z" && azurerm_key_vault_secret.this.not_before_date == "2026-12-13T00:00:00Z"
    error_message = "The vault secret should carry a content type and the client secret's own start and end dates."
  }

  assert {
    condition     = output.secret_name == "arc-onboarding-client-secret" && output.secret_id == "https://kv-contoso-arc.vault.azure.net/secrets/arc-onboarding-client-secret"
    error_message = "The outputs should give the secret's name and versionless id."
  }

  assert {
    condition     = output.key_vault_name == "kv-contoso-arc" && output.key_vault_uri == "https://kv-contoso-arc.vault.azure.net/"
    error_message = "The outputs should give the vault's name and URI."
  }
}

run "outputs_map_onto_ansible_and_puppet" {
  command = apply

  assert {
    condition     = output.client_id == "00000000-0000-0000-0000-000000000010" && output.tenant_id == "00000000-0000-0000-0000-000000000000"
    error_message = "The outputs should give the client id and tenant id."
  }

  assert {
    condition = output.ansible_variables == {
      azure_arc_auth_method              = "service_principal_secret"
      azure_arc_service_principal_id     = "00000000-0000-0000-0000-000000000010"
      azure_arc_service_principal_secret = "{{ lookup('azure.azcollection.azure_keyvault_secret', 'arc-onboarding-client-secret', vault_url='https://kv-contoso-arc.vault.azure.net') }}"
      azure_arc_tenant_id                = "00000000-0000-0000-0000-000000000000"
    }
    error_message = "The Ansible variables should be the role's sign-in variables, with the secret as a Key Vault lookup."
  }

  assert {
    condition = output.puppet_hiera_data == {
      "azure_arc::auth_method"          = "service_principal_secret"
      "azure_arc::service_principal_id" = "00000000-0000-0000-0000-000000000010"
      "azure_arc::tenant_id"            = "00000000-0000-0000-0000-000000000000"
    }
    error_message = "The Puppet Hiera data should be the class's sign-in parameters."
  }

  assert {
    condition     = !strcontains(jsonencode(output.ansible_variables), "mock-client-secret")
    error_message = "No output should carry the secret's value."
  }
}

run "onboarding_role_only_on_the_resource_groups" {
  command = apply

  variables {
    resource_group_ids = {
      production  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-prd"
      development = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-contoso-arc-dev"
    }
  }

  assert {
    condition     = length(azurerm_role_assignment.onboarding) == 2 && azurerm_role_assignment.onboarding["development"].scope == var.resource_group_ids.development && azurerm_role_assignment.onboarding["production"].scope == var.resource_group_ids.production
    error_message = "The onboarding role should be granted on each resource group given, and nowhere else."
  }

  assert {
    condition     = azurerm_role_assignment.onboarding["development"].role_definition_id == "/subscriptions/00000000-0000-0000-0000-000000000001/providers/Microsoft.Authorization/roleDefinitions/b64e21ea-ac4e-4cdf-9dc9-5b892992bee7"
    error_message = "The role should be Azure Connected Machine Onboarding, named in the scope's own subscription as Azure reports it."
  }

  assert {
    condition     = alltrue([for ra in azurerm_role_assignment.onboarding : ra.principal_id == azuread_service_principal.this.object_id && ra.principal_type == "ServicePrincipal" && ra.skip_service_principal_aad_check])
    error_message = "Each assignment should be to the new service principal, without waiting for Entra to replicate it."
  }

  assert {
    condition     = output.onboarding_targets.development.subscription_id == "00000000-0000-0000-0000-000000000001" && output.onboarding_targets.development.resource_group == "rg-contoso-arc-dev" && output.onboarding_targets.production.resource_group == "rg-contoso-arc-prd"
    error_message = "onboarding_targets should give each group's subscription and name, as the Ansible role and Puppet class take them."
  }

  assert {
    condition     = sort(keys(output.onboarding_role_assignment_ids)) == tolist(["development", "production"]) && length(output.connectivity_role_assignment_ids) == 0 && length(azurerm_role_assignment.connectivity) == 0
    error_message = "The output should map each resource group to its role assignment."
  }

  assert {
    condition     = output.subscription_ids == tolist(["00000000-0000-0000-0000-000000000000", "00000000-0000-0000-0000-000000000001"])
    error_message = "The output should list each subscription machines can join once."
  }
}

run "connectivity_resources_get_the_onboarding_role" {
  command = apply

  variables {
    connectivity_resource_ids = {
      private_link_scope = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-contoso-network/providers/Microsoft.HybridCompute/privateLinkScopes/pls-contoso-arc"
      gateway            = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-contoso-network/providers/Microsoft.HybridCompute/gateways/gw-contoso-arc"
    }
  }

  assert {
    condition     = length(azurerm_role_assignment.onboarding) == 1 && length(azurerm_role_assignment.connectivity) == 2
    error_message = "The onboarding role should be granted on the resource group and on each connectivity resource."
  }

  assert {
    condition     = azurerm_role_assignment.connectivity["private_link_scope"].scope == var.connectivity_resource_ids.private_link_scope && azurerm_role_assignment.connectivity["private_link_scope"].role_definition_id == "/subscriptions/00000000-0000-0000-0000-000000000002/providers/Microsoft.Authorization/roleDefinitions/b64e21ea-ac4e-4cdf-9dc9-5b892992bee7"
    error_message = "The private link scope's assignment should be the onboarding role on the scope alone, in its own subscription."
  }

  assert {
    condition     = alltrue([for ra in azurerm_role_assignment.connectivity : ra.principal_id == azuread_service_principal.this.object_id && ra.principal_type == "ServicePrincipal"])
    error_message = "Each connectivity assignment should be to the service principal."
  }

  assert {
    condition     = sort(keys(output.connectivity_role_assignment_ids)) == tolist(["gateway", "private_link_scope"]) && sort(keys(output.onboarding_role_assignment_ids)) == tolist(["production"])
    error_message = "The outputs should keep resource groups and connectivity resources apart."
  }
}

run "rotation_follows_the_inputs" {
  command = apply

  variables {
    secret_rotation_days    = 7
    secret_validity_days    = 21
    secret_rotation_trigger = "suspected-leak-2026-12-13"
  }

  assert {
    condition     = time_rotating.this.rotation_days == 7 && time_rotating.this.triggers.rotation_trigger == "suspected-leak-2026-12-13"
    error_message = "The rotation clock should take the period and the manual trigger."
  }

  assert {
    condition     = azuread_application_password.this.end_date == "2027-01-03T00:00:00Z" && azurerm_key_vault_secret.this.expiration_date == "2027-01-03T00:00:00Z"
    error_message = "The secret and its vault copy should expire 21 days after the base time."
  }
}

run "secret_settings_follow_the_inputs" {
  command = apply

  variables {
    secret_name         = "azure-arc--service-principal-secret"
    secret_content_type = "application/x-arc-client-secret"
    secret_tags         = { purpose = "arc-onboarding" }
  }

  assert {
    condition     = azurerm_key_vault_secret.this.name == "azure-arc--service-principal-secret" && azurerm_key_vault_secret.this.content_type == "application/x-arc-client-secret" && azurerm_key_vault_secret.this.tags == tomap({ purpose = "arc-onboarding" })
    error_message = "The vault secret should take the name, content type and tags given."
  }

  assert {
    condition     = strcontains(output.ansible_variables.azure_arc_service_principal_secret, "'azure-arc--service-principal-secret'")
    error_message = "The Ansible lookup should read the secret by the name given."
  }
}

run "secret_readers_get_secrets_user_on_the_secret" {
  command = apply

  variables {
    key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-contoso-arc-shared/providers/Microsoft.KeyVault/vaults/kv-contoso-arc"
    secret_readers = {
      ansible_runner = { principal_id = "00000000-0000-0000-0000-000000000020", principal_type = "ServicePrincipal" }
      platform_team  = { principal_id = "00000000-0000-0000-0000-000000000021" }
    }
  }

  assert {
    condition     = alltrue([for ra in azurerm_role_assignment.secret_reader : ra.scope == azurerm_key_vault_secret.this.resource_versionless_id])
    error_message = "Each reader should be granted on the one secret, without a version, and not on the vault."
  }

  assert {
    condition     = alltrue([for ra in azurerm_role_assignment.secret_reader : ra.role_definition_id == "/subscriptions/00000000-0000-0000-0000-000000000003/providers/Microsoft.Authorization/roleDefinitions/4633458b-17de-408a-b874-0445c86b69e6"])
    error_message = "The role should be Key Vault Secrets User, named in the vault's subscription."
  }

  assert {
    condition     = azurerm_role_assignment.secret_reader["ansible_runner"].principal_type == "ServicePrincipal" && azurerm_role_assignment.secret_reader["ansible_runner"].skip_service_principal_aad_check
    error_message = "A service principal reader should be typed, so a new one need not have replicated."
  }

  assert {
    condition     = azurerm_role_assignment.secret_reader["platform_team"].principal_id == "00000000-0000-0000-0000-000000000021" && !azurerm_role_assignment.secret_reader["platform_team"].skip_service_principal_aad_check
    error_message = "A reader of no given type should be granted without skipping Entra's check."
  }

  assert {
    condition     = sort(keys(output.secret_reader_role_assignment_ids)) == tolist(["ansible_runner", "platform_team"])
    error_message = "The output should map each reader to its role assignment."
  }
}

run "owners_and_notes_reach_both_objects" {
  command = apply

  variables {
    owner_object_ids             = ["00000000-0000-0000-0000-000000000030", "00000000-0000-0000-0000-000000000031"]
    notes                        = "Owned by the contoso platform team."
    service_management_reference = "CMDB-0001"
    description                  = "Connects contoso servers to Azure Arc."
  }

  assert {
    condition     = azuread_application.this.owners == toset(var.owner_object_ids) && azuread_service_principal.this.owners == toset(var.owner_object_ids)
    error_message = "The owners should own the application and the service principal."
  }

  assert {
    condition     = azuread_application.this.notes == var.notes && azuread_service_principal.this.notes == var.notes && azuread_application.this.service_management_reference == "CMDB-0001"
    error_message = "The notes and service management reference should be set."
  }

  assert {
    condition     = azuread_application.this.description == var.description && azuread_service_principal.this.description == var.description
    error_message = "The description should be set on both."
  }
}

run "timeouts_reach_the_resources" {
  command = plan

  variables {
    timeouts = {
      application     = { create = "10m" }
      role_assignment = { delete = "1h30m" }
    }
  }

  assert {
    condition     = azuread_application.this.timeouts.create == "10m" && azuread_application.this.timeouts.delete == null
    error_message = "A timeout given should be set, and one left out left to the provider."
  }

  assert {
    condition     = alltrue([for ra in azurerm_role_assignment.onboarding : ra.timeouts.delete == "1h30m"])
    error_message = "The role assignment timeouts should apply to every assignment."
  }
}

run "resource_providers_registered_when_asked" {
  command = apply

  variables {
    register_resource_providers = true
  }

  assert {
    condition     = toset(keys(azurerm_resource_provider_registration.this)) == toset(["Microsoft.HybridCompute", "Microsoft.GuestConfiguration", "Microsoft.HybridConnectivity", "Microsoft.AzureArcData"])
    error_message = "The four Arc resource providers should be registered by default."
  }

  assert {
    condition     = length(output.resource_provider_registration_ids) == 4
    error_message = "The output should give each registration's id."
  }
}

run "resource_providers_follow_the_list" {
  command = apply

  variables {
    register_resource_providers = true
    resource_providers          = ["Microsoft.HybridCompute", "Microsoft.GuestConfiguration", "Microsoft.HybridConnectivity", "Microsoft.Compute"]
  }

  assert {
    condition     = contains(keys(azurerm_resource_provider_registration.this), "Microsoft.Compute") && !contains(keys(azurerm_resource_provider_registration.this), "Microsoft.AzureArcData")
    error_message = "The list given should replace the default."
  }

  assert {
    condition     = output.resource_providers == var.resource_providers
    error_message = "The resource_providers output should give the list, for registering it in other subscriptions."
  }
}

run "registration_beyond_the_provider_subscription_warns" {
  command = plan

  variables {
    register_resource_providers = true
    resource_group_ids          = { development = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-contoso-arc-dev" }
  }

  expect_failures = [check.resource_providers_cover_every_subscription]
}

run "registration_without_the_arc_providers_warns" {
  command = plan

  variables {
    register_resource_providers = true
    resource_providers          = ["Microsoft.HybridCompute", "Microsoft.Compute"]
  }

  expect_failures = [check.resource_providers_include_arc]
}

run "a_secret_of_a_year_or_more_warns" {
  command = plan

  variables {
    secret_validity_days = 365
  }

  expect_failures = [check.secret_lifetime_under_a_year]
}

# Inputs the plan refuses.

run "no_resource_group_fails" {
  command = plan
  variables { resource_group_ids = {} }
  expect_failures = [var.resource_group_ids]
}

run "a_subscription_scope_fails" {
  command = plan
  variables { resource_group_ids = { production = "/subscriptions/00000000-0000-0000-0000-000000000000" } }
  expect_failures = [var.resource_group_ids]
}

run "a_resource_in_place_of_a_group_fails" {
  command = plan
  variables { resource_group_ids = { production = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-prd/providers/Microsoft.HybridCompute/machines/web01" } }
  expect_failures = [var.resource_group_ids]
}

run "a_resource_group_listed_twice_fails" {
  command = plan
  variables {
    resource_group_ids = {
      production = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-prd"
      also       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/RG-CONTOSO-ARC-PRD"
    }
  }
  expect_failures = [var.resource_group_ids]
}

run "a_resource_group_key_that_is_not_a_name_fails" {
  command = plan
  variables { resource_group_ids = { "rg contoso" = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-prd" } }
  expect_failures = [var.resource_group_ids]
}

run "a_key_vault_id_of_another_kind_fails" {
  command = plan
  variables { key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-shared/providers/Microsoft.Storage/storageAccounts/stcontosoarc" }
  expect_failures = [var.key_vault_id]
}

run "a_secret_name_key_vault_refuses_fails" {
  command = plan
  variables { secret_name = "arc_onboarding_secret" }
  expect_failures = [var.secret_name]
}

run "an_empty_content_type_fails" {
  command = plan
  variables { secret_content_type = " " }
  expect_failures = [var.secret_content_type]
}

run "a_rotation_of_part_of_a_day_fails" {
  command = plan
  variables { secret_rotation_days = 0.5 }
  expect_failures = [var.secret_rotation_days]
}

run "a_secret_expiring_before_its_rotation_fails" {
  command = plan
  variables {
    secret_rotation_days = 30
    secret_validity_days = 30
  }
  expect_failures = [var.secret_validity_days]
}

run "a_secret_of_more_than_two_years_fails" {
  command = plan
  variables { secret_validity_days = 731 }
  expect_failures = [var.secret_validity_days]
}

run "a_reader_that_is_not_an_object_id_fails" {
  command = plan
  variables { secret_readers = { ansible_runner = { principal_id = "ansible-runner" } } }
  expect_failures = [var.secret_readers]
}

run "a_reader_of_an_unknown_type_fails" {
  command = plan
  variables { secret_readers = { ansible_runner = { principal_id = "00000000-0000-0000-0000-000000000020", principal_type = "ManagedIdentity" } } }
  expect_failures = [var.secret_readers]
}

run "a_reader_named_twice_fails" {
  command = plan
  variables {
    secret_readers = {
      ansible_runner = { principal_id = "00000000-0000-0000-0000-000000000020" }
      awx            = { principal_id = "00000000-0000-0000-0000-000000000020" }
    }
  }
  expect_failures = [var.secret_readers]
}

run "a_connectivity_resource_of_another_kind_fails" {
  command = plan
  variables { connectivity_resource_ids = { private_endpoint = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-contoso-network/providers/Microsoft.Network/privateEndpoints/pe-contoso-arc" } }
  expect_failures = [var.connectivity_resource_ids]
}

run "a_connectivity_resource_in_a_listed_group_fails" {
  command = plan
  variables { connectivity_resource_ids = { private_link_scope = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-contoso-arc-prd/providers/Microsoft.HybridCompute/privateLinkScopes/pls-contoso-arc" } }
  expect_failures = [var.connectivity_resource_ids]
}

run "an_owner_that_is_not_an_object_id_fails" {
  command = plan
  variables { owner_object_ids = ["platform-team@contoso.com"] }
  expect_failures = [var.owner_object_ids]
}

run "a_resource_provider_that_is_not_a_namespace_fails" {
  command = plan
  variables { resource_providers = ["HybridCompute"] }
  expect_failures = [var.resource_providers]
}

run "a_timeout_that_is_not_a_duration_fails" {
  command = plan
  variables { timeouts = { key_vault_secret = { create = "10 minutes" } } }
  expect_failures = [var.timeouts]
}

run "a_display_name_with_spaces_around_fails" {
  command = plan
  variables { display_name = "sp-contoso-arc-onboarding " }
  expect_failures = [var.display_name]
}

run "a_description_longer_than_graph_allows_fails" {
  command = plan
  variables { description = format("%01025d", 0) }
  expect_failures = [var.description]
}
