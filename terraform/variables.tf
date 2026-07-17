
variable "project_name" { default = "aegis-v4" }
variable "operator_ip" {
  description = "Operator IPv4 address in CIDR notation for management access."
  type        = string

  validation {
    condition     = can(cidrhost(var.operator_ip, 0)) && can(regex("^([0-9]{1,3}[.]){3}[0-9]{1,3}/([0-9]|[12][0-9]|3[0-2])$", var.operator_ip))
    error_message = "operator_ip must be a valid IPv4 CIDR, for example 203.0.113.10/32."
  }
}
variable "ssh_public_key_path" { default = "~/.ssh/id_ed25519.pub" }
variable "vm_admin_user" { default = "ansible_user" }
variable "azure_subscription_id" {}
variable "azure_locations" {
  type    = list(string)
  default = ["australiaeast", "australiasoutheast", "southeastasia"]
}
variable "azure_vm_size" { default = "Standard_D2s_v5" }
variable "azure_image_id" {
  description = "Custom image ID for the VMs. If null, standard Ubuntu 22.04 is used."
  type        = string
  default     = null
}
