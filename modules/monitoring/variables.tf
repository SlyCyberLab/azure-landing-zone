variable "name" { type = string }
variable "resource_group_name" { type = string }
variable "location" { type = string }
variable "tags" { type = map(string) }
variable "alert_email" { type = string }
variable "monthly_budget" { type = number }
