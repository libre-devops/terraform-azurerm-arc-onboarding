output "ansible_variables" {
  description = "The libre_devops.azure_arc role's sign-in variables, the secret as a Key Vault lookup."
  value       = module.arc_onboarding.ansible_variables
}

output "client_id" {
  description = "Application (client) id of the onboarding service principal."
  value       = module.arc_onboarding.client_id
}

output "key_vault_name" {
  description = "Name of the vault holding the secret."
  value       = module.arc_onboarding.key_vault_name
}

output "onboarding_role_assignment_ids" {
  description = "Each resource group's onboarding role assignment, by inventory group."
  value       = module.arc_onboarding.onboarding_role_assignment_ids
}

output "puppet_hiera_data" {
  description = "The azure_arc class's sign-in parameters as Hiera keys."
  value       = module.arc_onboarding.puppet_hiera_data
}

output "secret_expiration_date" {
  description = "When the current client secret stops working."
  value       = module.arc_onboarding.secret_expiration_date
}

output "secret_id" {
  description = "Versionless Key Vault id of the secret."
  value       = module.arc_onboarding.secret_id
}

output "secret_reader_role_assignment_ids" {
  description = "The Ansible control node's role assignment on the secret."
  value       = module.arc_onboarding.secret_reader_role_assignment_ids
}

output "subscription_ids" {
  description = "The subscriptions machines can join."
  value       = module.arc_onboarding.subscription_ids
}

output "tenant_id" {
  description = "Tenant id of the onboarding service principal."
  value       = module.arc_onboarding.tenant_id
}
