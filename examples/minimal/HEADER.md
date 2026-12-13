<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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

# Minimal example

The smallest useful call: an onboarding identity allowed to connect machines to Azure Arc in one
resource group, with its client secret in a new vault under the defaults (rotated every 30 days,
valid for 90). The vault uses Azure RBAC and lets in only the runner's public IP; the identity
Terraform runs as gets Key Vault Secrets Officer on it to write the secret, and is listed as the
application's owner. Purge protection is off only so the example can be torn down.

Needs, for the identity Terraform runs as: the right to register applications, Owner or User Access
Administrator on the subscription (to grant the roles), and Microsoft.KeyVault and the Arc resource
providers registrable in the subscription.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
