variable "name" { type = string }
variable "resource_group_name" { type = string }
variable "location" { type = string }
variable "subnet_id" { type = string }
variable "ssh_public_key" { type = string }
variable "tags" { type = map(string) }
variable "size" {
  type    = string
  default = "Standard_F1als_v7"
}
