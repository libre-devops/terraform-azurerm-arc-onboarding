output "ansible_variables" {
  description = "The libre_devops.azure_arc role's sign-in variables, the secret as a Key Vault lookup."
  value       = module.arc_onboarding.ansible_variables
}

output "client_id" {
  description = "Application (client) id of the onboarding service principal."
  value       = module.arc_onboarding.client_id
}

output "key_vault_uri" {
  description = "URI of the vault holding the secret."
  value       = module.arc_onboarding.key_vault_uri
}

output "puppet_hiera_data" {
  description = "The azure_arc class's sign-in parameters as Hiera keys."
  value       = module.arc_onboarding.puppet_hiera_data
}

output "secret_name" {
  description = "Name of the Key Vault secret holding the client secret."
  value       = module.arc_onboarding.secret_name
}

output "tenant_id" {
  description = "Tenant id of the onboarding service principal."
  value       = module.arc_onboarding.tenant_id
}
