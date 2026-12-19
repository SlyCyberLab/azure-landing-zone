locals {
  builtin = "/providers/Microsoft.Authorization/policyDefinitions"
}

resource "azurerm_resource_group_policy_assignment" "require_tag" {
  name                 = "require-tag-${var.required_tag}"
  resource_group_id    = var.resource_group_id
  policy_definition_id = "${local.builtin}/871b6d14-10aa-478d-b590-94f262ecfa99"
  parameters = jsonencode({
    tagName = { value = var.required_tag }
  })
}

resource "azurerm_resource_group_policy_assignment" "allowed_locations" {
  name                 = "allowed-locations"
  resource_group_id    = var.resource_group_id
  policy_definition_id = "${local.builtin}/e56962a6-4747-49cd-b67b-bf8b01975c4c"
  parameters = jsonencode({
    listOfAllowedLocations = { value = var.allowed_locations }
  })
}

resource "azurerm_resource_group_policy_assignment" "storage_no_public" {
  name                 = "storage-no-public-access"
  resource_group_id    = var.resource_group_id
  policy_definition_id = "${local.builtin}/b2982f36-99f2-4db5-8eff-283140c09693"
  parameters = jsonencode({
    effect = { value = "Deny" }
  })
}
