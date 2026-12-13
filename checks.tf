# check blocks run after every plan and apply and warn, without blocking, when a setting goes
# against Microsoft's advice or leaves a step undone. Each can be the right call; the warning makes it
# a visible one.

# Microsoft recommends a client secret expires in less than 12 months.
check "secret_lifetime_under_a_year" {
  assert {
    condition     = var.secret_validity_days < 365
    error_message = "secret_validity_days is ${var.secret_validity_days}. Microsoft recommends a client secret expires in less than 12 months."
  }
}

# azurerm registers resource providers only in the subscription it is configured for, so a resource
# group in any other subscription needs them registered there too, or machines cannot join it.
check "resource_providers_cover_every_subscription" {
  assert {
    condition = !var.register_resource_providers || length(setsubtract(
      local.subscription_ids, [for c in data.azurerm_client_config.current : lower(c.subscription_id)]
    )) == 0
    error_message = "The resource providers are registered only in the azurerm provider's subscription. Register them in ${join(", ", setsubtract(local.subscription_ids, [for c in data.azurerm_client_config.current : lower(c.subscription_id)]))} as well, where resource_group_ids has groups: see the README."
  }
}

# Microsoft Learn lists these three as needed for Arc-enabled servers in every subscription machines
# join; registering a list without one of them leaves onboarding to fail there.
check "resource_providers_include_arc" {
  assert {
    condition = !var.register_resource_providers || length(setsubtract(
      ["microsoft.hybridcompute", "microsoft.guestconfiguration", "microsoft.hybridconnectivity"],
      [for rp in var.resource_providers : lower(rp)]
    )) == 0
    error_message = "resource_providers leaves out ${join(", ", [for rp in ["Microsoft.HybridCompute", "Microsoft.GuestConfiguration", "Microsoft.HybridConnectivity"] : rp if !contains([for given in var.resource_providers : lower(given)], lower(rp))])}, which Microsoft Learn lists as needed for Arc-enabled servers."
  }
}
