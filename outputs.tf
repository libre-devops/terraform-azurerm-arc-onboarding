output "ansible_variables" {
  description = "The libre_devops.azure_arc role's sign-in variables, ready for group_vars. The secret is a lookup that the control node runs against Key Vault when the play runs, never the value."
  value = {
    azure_arc_auth_method              = "service_principal_secret"
    azure_arc_service_principal_id     = azuread_application.this.client_id
    azure_arc_service_principal_secret = "{{ lookup('azure.azcollection.azure_keyvault_secret', '${azurerm_key_vault_secret.this.name}', vault_url='${trimsuffix(regex("^https://[^/]+/", azurerm_key_vault_secret.this.versionless_id), "/")}') }}"
    azure_arc_tenant_id                = azuread_service_principal.this.application_tenant_id
  }
}

output "application_object_id" {
  description = "Object id of the application."
  value       = azuread_application.this.object_id
}

output "client_id" {
  description = "Application (client) id of the service principal: azure_arc_service_principal_id for Ansible, azure_arc::service_principal_id for Puppet, --service-principal-id for azcmagent."
  value       = azuread_application.this.client_id
}

output "connectivity_role_assignment_ids" {
  description = "Map of each connectivity_resource_ids key to the id of the onboarding role assignment on that resource."
  value       = { for k, ra in azurerm_role_assignment.connectivity : k => ra.id }
}

output "key_vault_name" {
  description = "Name of the Key Vault holding the secret, as a Key Vault Hiera backend's vault_name takes it."
  value       = local.key_vault_name
}

output "key_vault_uri" {
  description = "URI of the Key Vault holding the secret, such as https://kv-contoso-arc.vault.azure.net/."
  value       = regex("^https://[^/]+/", azurerm_key_vault_secret.this.versionless_id)
}

output "onboarding_role_assignment_ids" {
  description = "Map of each resource_group_ids key to the id of the Azure Connected Machine Onboarding role assignment on that resource group."
  value       = { for k, ra in azurerm_role_assignment.onboarding : k => ra.id }
}

output "onboarding_targets" {
  description = "Map of each resource_group_ids key to the subscription id and resource group name its machines join: azure_arc_subscription_id and azure_arc_resource_group for Ansible, azure_arc::subscription_id and azure_arc::resource_group for Puppet."
  value = {
    for k, id in var.resource_group_ids : k => {
      resource_group  = regex("(?i)/resourceGroups/([^/]+)$", id)[0]
      subscription_id = local.resource_group_subscription_ids[k]
    }
  }
}

output "puppet_hiera_data" {
  description = "The azure_arc class's sign-in parameters as Hiera keys. The secret comes from Key Vault through a Hiera backend: see the README."
  value = {
    "azure_arc::auth_method"          = "service_principal_secret"
    "azure_arc::service_principal_id" = azuread_application.this.client_id
    "azure_arc::tenant_id"            = azuread_service_principal.this.application_tenant_id
  }
}

output "resource_provider_registration_ids" {
  description = "Map of each resource provider the module registered to its id. Empty unless register_resource_providers is true."
  value       = { for name, rp in azurerm_resource_provider_registration.this : name => rp.id }
}

output "resource_providers" {
  description = "The resource providers machines need in each subscription they join, for registering them in subscriptions the module does not reach."
  value       = var.resource_providers
}

output "secret_expiration_date" {
  description = "When the current client secret stops working, in RFC 3339."
  value       = azuread_application_password.this.end_date
}

output "secret_id" {
  description = "Versionless Key Vault id of the secret, https://<vault>.vault.azure.net/secrets/<name>, which always reads the newest version."
  value       = azurerm_key_vault_secret.this.versionless_id
}

output "secret_name" {
  description = "Name of the Key Vault secret holding the client secret."
  value       = azurerm_key_vault_secret.this.name
}

output "secret_reader_role_assignment_ids" {
  description = "Map of each secret_readers key to the id of its Key Vault Secrets User role assignment on the secret."
  value       = { for k, ra in azurerm_role_assignment.secret_reader : k => ra.id }
}

output "secret_resource_id" {
  description = "Azure Resource Manager id of the secret, without a version: the scope of the secret readers' role assignments."
  value       = azurerm_key_vault_secret.this.resource_versionless_id
}

output "secret_rotation_date" {
  description = "When the next plan after it makes a new client secret, in RFC 3339."
  value       = time_rotating.this.rotation_rfc3339
}

output "service_principal_object_id" {
  description = "Object id of the service principal, for granting it anything more, such as Azure Connected Machine Resource Administrator to let a disconnect delete machines."
  value       = azuread_service_principal.this.object_id
}

output "subscription_ids" {
  description = "The subscriptions of resource_group_ids, in lower case: each needs the Arc resource providers registered."
  value       = local.subscription_ids
}

output "tenant_id" {
  description = "Tenant id of the service principal: azure_arc_tenant_id for Ansible, azure_arc::tenant_id for Puppet, --tenant-id for azcmagent."
  value       = azuread_service_principal.this.application_tenant_id
}
