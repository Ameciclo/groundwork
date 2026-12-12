variable "subscription_id" {
  description = "Azure subscription that holds the infrastructure"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "westus3"
}

variable "project_name" {
  description = "Prefix of every resource name"
  type        = string
  default     = "ameciclo"
}

variable "environment" {
  description = "Environment tag; its first four letters end the storage account name"
  type        = string
  default     = "production"
}

variable "entra_admin_group_object_id" {
  description = "Entra ID group (TI Ameciclo) granted VM SSH login and Postgres admin access"
  type        = string
}

variable "admin_ssh_public_key" {
  description = "SSH public key the VM accepts (AAD login also works, see docs/connecting.md)"
  type        = string
}

variable "postgres_tunnel_port" {
  description = "Local port of the SSH tunnel to the Postgres server"
  type        = number
  default     = 15433
}

# Firewall of the public Postgres endpoint: closed unless one of these opens it.
variable "postgres_allowed_ips" {
  description = "Single IPv4 addresses allowed to reach the public Postgres endpoint"
  type        = list(string)
  default     = []
}

variable "postgres_allow_cloudflare" {
  description = "Allow Cloudflare's published IPv4 ranges (needed by Hyperdrive)"
  type        = bool
  default     = false
}

variable "postgres_allow_all_ips" {
  description = "Allow every IPv4 address (avoid)"
  type        = bool
  default     = false
}
