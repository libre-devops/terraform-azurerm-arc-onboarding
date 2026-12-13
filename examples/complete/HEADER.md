<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Every input: two resource groups keyed by the inventory group whose servers join each, an optional
Azure Arc private link scope outside them (`private_link_scope_id`), a fortnightly rotation with a
45-day secret, a secret named `azure-arc--service-principal-secret` so a Puppet Key Vault Hiera
backend finds it under `azure_arc::service_principal_secret`, a user-assigned identity standing in
for an Ansible control node as the secret's reader, timeouts, and resource provider registration
when `register_resource_providers` is true (leave it off where the providers are registered
already: see the module README).

Needs the same permissions as the minimal example, with `register/action` on the subscription if
the resource providers are registered.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
