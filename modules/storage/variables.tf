variable "name" { type = string }
variable "resource_group_name" { type = string }
variable "location" { type = string }
variable "tags" { type = map(string) }
variable "enable_private_endpoint" {
  type    = bool
  default = false
}
variable "subnet_id" {
  type    = string
  default = ""
}
variable "linked_vnet_ids" {
  type    = map(string)
  default = {}
}
