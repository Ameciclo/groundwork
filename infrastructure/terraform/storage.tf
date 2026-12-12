# Also holds the Terraform state (container `pulumi-state`, not managed here).
resource "azurerm_storage_account" "main" {
  name                            = "${var.project_name}stor${substr(var.environment, 0, 4)}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = var.location
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  access_tier                     = "Hot"
  allow_nested_items_to_be_public = true
  shared_access_key_enabled       = true
  min_tls_version                 = "TLS1_2"
  tags                            = local.common_tags

  network_rules {
    default_action             = "Allow"
    bypass                     = ["AzureServices"]
    virtual_network_subnet_ids = [azurerm_subnet.vm.id]
  }

  lifecycle {
    prevent_destroy = true
    # Unset in Azure, which means "Enabled"; the provider wants to write it out
    ignore_changes = [public_network_access]
  }
}

resource "azurerm_storage_container" "main" {
  for_each = {
    media   = "blob" # public read of individual blobs (Strapi uploads)
    backups = "private"
    logs    = "private"
  }

  name                  = each.key
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = each.value

  lifecycle {
    prevent_destroy = true
  }
}
