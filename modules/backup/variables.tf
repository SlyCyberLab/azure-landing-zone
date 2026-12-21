variable "name" { type = string }
variable "resource_group_name" { type = string }
variable "location" { type = string }
variable "vm_ids" { type = map(string) }
variable "tags" { type = map(string) }
