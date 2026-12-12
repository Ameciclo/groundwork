terraform {
  required_version = ">= 1.11"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
    postgresql = {
      source  = "cyrilgdn/postgresql"
      version = "~> 1.27"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }

  # Same private container the Pulumi state used, so the RBAC already in place
  # (TI Ameciclo and the CI identity) applies unchanged. The old Pulumi files
  # live next to this one, under `.pulumi/`.
  backend "azurerm" {
    resource_group_name  = "ameciclo-rg-prod"
    storage_account_name = "ameciclostorprod"
    container_name       = "pulumi-state"
    key                  = "terraform/prod.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {
    virtual_machine {
      # Deleting or replacing the VM leaves its disk behind, as a last resort
      delete_os_disk_on_deletion = false
    }
  }

  subscription_id = var.subscription_id

  # Never let a plan/apply register resource providers on the subscription.
  resource_provider_registrations = "none"
}

provider "azuread" {}

# Reaches the server through an SSH tunnel to the VM, with an AAD token in
# PGPASSWORD (see the root README, "Databases and users"). It connects only to
# refresh or change a role, grant or extension, so `-refresh=false` plans need
# no tunnel.
provider "postgresql" {
  host      = "localhost"
  port      = var.postgres_tunnel_port
  username  = "TI Ameciclo"
  sslmode   = "require"
  superuser = false
}
