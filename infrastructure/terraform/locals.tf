locals {
  common_tags = {
    Environment = var.environment
    Project     = var.project_name
    # Still "pulumi" so the migration is a strict no-op on Azure. Change it to
    # "terraform" in a later PR: it updates the tags of every resource in place.
    ManagedBy  = "pulumi"
    CostCenter = "ameciclo-infrastructure"
  }

  # Cloudflare's published IPv4 ranges (https://www.cloudflare.com/ips-v4).
  # Azure Postgres firewall rules are IPv4 only. Firewall rules are keyed by
  # position, so append new ranges instead of reordering the list.
  cloudflare_ipv4_cidrs = [
    "173.245.48.0/20",
    "103.21.244.0/22",
    "103.22.200.0/22",
    "103.31.4.0/22",
    "141.101.64.0/18",
    "108.162.192.0/18",
    "190.93.240.0/20",
    "188.114.96.0/20",
    "197.234.240.0/22",
    "198.41.128.0/17",
    "162.158.0.0/15",
    "104.16.0.0/13",
    "104.24.0.0/14",
    "172.64.0.0/13",
    "131.0.72.0/22",
  ]
}

data "azurerm_client_config" "current" {}
