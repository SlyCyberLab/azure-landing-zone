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
  allowed_sources     = ["10.11.0.0/16", "10.12.0.0/16"]
  tags                = local.tags
}

module "spoke_app" {
  source              = "../../modules/networking"
  name                = "spoke-app"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = ["10.11.0.0/16"]
  subnet_prefix       = "10.11.1.0/24"
  allowed_sources     = ["10.10.0.0/16"]
  tags                = local.tags
}

module "spoke_data" {
  source              = "../../modules/networking"
  name                = "spoke-data"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = ["10.12.0.0/16"]
  subnet_prefix       = "10.12.1.0/24"
  allowed_sources     = ["10.10.0.0/16"]
  tags                = local.tags
}

locals {
  spokes = {
    app  = module.spoke_app
    data = module.spoke_data
  }
}

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  for_each                  = local.spokes
  name                      = "peer-hub-to-${each.key}"
  resource_group_name       = azurerm_resource_group.main.name
  virtual_network_name      = module.hub.vnet_name
  remote_virtual_network_id = each.value.vnet_id
  allow_forwarded_traffic   = true
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  for_each                  = local.spokes
  name                      = "peer-${each.key}-to-hub"
  resource_group_name       = azurerm_resource_group.main.name
  virtual_network_name      = each.value.vnet_name
  remote_virtual_network_id = module.hub.vnet_id
  allow_forwarded_traffic   = true
}


module "policy" {
  source            = "../../modules/policy"
  resource_group_id = azurerm_resource_group.main.id
  required_tag      = "project"
  allowed_locations = ["eastus"]
}

module "storage" {
  source                  = "../../modules/storage"
  name                    = "slylzdevdata01"
  enable_private_endpoint = true
  subnet_id               = module.hub.subnet_id
  linked_vnet_ids = {
    data = module.spoke_data.vnet_id
    app  = module.spoke_app.vnet_id
  }
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}


variable "alert_email" { type = string }

module "monitoring" {
  source              = "../../modules/monitoring"
  name                = "landingzone-dev"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
  alert_email         = var.alert_email
  monthly_budget      = 20
}

resource "azurerm_monitor_diagnostic_setting" "storage_blob" {
  name                       = "diag-storage-blob"
  target_resource_id         = "${module.storage.id}/blobServices/default"
  log_analytics_workspace_id = module.monitoring.workspace_id

  enabled_log { category = "StorageRead" }
  enabled_log { category = "StorageWrite" }
  enabled_log { category = "StorageDelete" }
}

variable "ssh_public_key" { type = string }

module "compute" {
  for_each            = local.vm_requests
  source              = "../../modules/compute"
  name                = each.value.name
  size                = each.value.size
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = module.spoke_app.subnet_id
  ssh_public_key      = var.ssh_public_key
  tags                = merge(local.tags, try({ expires = each.value.expires, requested_by = each.value.owner }, {}))
}

resource "azurerm_role_assignment" "vm_blob_reader" {
  for_each             = module.compute
  scope                = module.storage.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = each.value.principal_id
  principal_type       = "ServicePrincipal"
}


resource "azurerm_storage_container" "data" {
  name                  = "data"
  storage_account_id    = module.storage.id
  container_access_type = "private"
}



module "backup" {
  source              = "../../modules/backup"
  name                = "landingzone-dev"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  vm_ids              = { for k, m in module.compute : k => m.vm_id }
  tags                = local.tags
}

locals {
  vm_requests = {
    for f in fileset("${path.module}/../../requests", "*.json") :
    trimsuffix(f, ".json") => jsondecode(file("${path.module}/../../requests/${f}"))
  }
}

moved {
  from = module.compute
  to   = module.compute["app01"]
}

moved {
  from = azurerm_role_assignment.vm_blob_reader
  to   = azurerm_role_assignment.vm_blob_reader["app01"]
}

moved {
  from = module.backup.azurerm_backup_protected_vm.this
  to   = module.backup.azurerm_backup_protected_vm.this["app01"]
}
