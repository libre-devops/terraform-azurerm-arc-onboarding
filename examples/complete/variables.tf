# Forwarded into the tags module for the DeployedBranch / DeployedRepo tags. The terraform-azure
# action fills these in CI via TF_VAR_deployed_branch / TF_VAR_deployed_repo; empty when run locally.
variable "deployed_branch" {
  description = "Git branch the deployment came from. Auto-filled in CI from TF_VAR_deployed_branch."
  type        = string
  default     = ""
}

variable "deployed_repo" {
  description = "Repository URL the deployment came from. Auto-filled in CI from TF_VAR_deployed_repo."
  type        = string
  default     = ""
}

variable "loc" {
  description = "Outfix: short Azure region code used in resource names (for example uks)."
  type        = string
  default     = "uks"
}

variable "private_link_scope_id" {
  description = "Resource id of an Azure Arc private link scope outside the example's groups, for the onboarding identity to read. Null grants none."
  type        = string
  default     = null
}

variable "regions" {
  description = "Map of short region codes to Azure region slugs."
  type        = map(string)
  default = {
    uks = "uksouth"
    ukw = "ukwest"
    eus = "eastus"
    euw = "westeurope"
  }
}

variable "register_resource_providers" {
  description = "Register the Arc resource providers in the subscription with the module. Leave false where they are registered already, which azurerm would refuse until they are imported."
  type        = bool
  default     = false
}

variable "secret_rotation_trigger" {
  description = "Change to make a new client secret on the next apply."
  type        = string
  default     = ""
}

variable "service_management_reference" {
  description = "Reference to the application in a service or asset management database. Null sets none."
  type        = string
  default     = null
}

variable "short" {
  description = "Infix: short product code used in resource names."
  type        = string
  default     = "ldo"
}
