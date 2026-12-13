locals {
  # The two built-in roles, by their ids, which are the same in every tenant. A role assignment's
  # role_definition_id is read back from Azure in the subscription-scoped form, so it is built for
  # the subscription of each scope; any other form would show the assignment replaced on every plan.
  onboarding_role_id   = "b64e21ea-ac4e-4cdf-9dc9-5b892992bee7" # Azure Connected Machine Onboarding
  secrets_user_role_id = "4633458b-17de-408a-b874-0445c86b69e6" # Key Vault Secrets User

  # Read from ids the variables have validated already. azurerm's parse_resource_id would refuse an
  # Arc gateway id, a type the provider does not know.
  key_vault_name            = regex("(?i)/providers/Microsoft\\.KeyVault/vaults/([^/]+)$", var.key_vault_id)[0]
  key_vault_subscription_id = regex("(?i)^/subscriptions/([^/]+)", var.key_vault_id)[0]

  # The subscription of each scope the service principal gets the onboarding role on.
  resource_group_subscription_ids = { for k, id in var.resource_group_ids : k => regex("(?i)^/subscriptions/([^/]+)", id)[0] }
  connectivity_subscription_ids   = { for k, id in var.connectivity_resource_ids : k => regex("(?i)^/subscriptions/([^/]+)", id)[0] }

  # The subscriptions machines can join, in lower case, for the outputs and the registration check.
  subscription_ids = sort(distinct([for id in values(local.resource_group_subscription_ids) : lower(id)]))

  # The secret's lifetime runs from the rotation's base time, which only changes when the secret is
  # rotated, so the end date stays put from plan to plan.
  secret_validity_hours = var.secret_validity_days * 24
}
