locals {
  tags = {
    project = "azure-labs"
    env     = "lab"
    owner   = "sly"
  }
}

resource "azurerm_resource_group" "main" {
  name     = "rg-landingzone-dev"
  location = "eastus"
  tags     = local.tags
}
