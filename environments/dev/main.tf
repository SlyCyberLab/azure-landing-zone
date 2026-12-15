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

module "hub" {
  source              = "../../modules/networking"
  name                = "hub"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = ["10.10.0.0/16"]
  subnet_prefix       = "10.10.1.0/24"
  tags                = local.tags
}

module "spoke_app" {
  source              = "../../modules/networking"
  name                = "spoke-app"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = ["10.11.0.0/16"]
  subnet_prefix       = "10.11.1.0/24"
  tags                = local.tags
}

module "spoke_data" {
  source              = "../../modules/networking"
  name                = "spoke-data"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = ["10.12.0.0/16"]
  subnet_prefix       = "10.12.1.0/24"
  tags                = local.tags
}
