# PostgreSQL server: a public endpoint (firewalled) AND a Private Endpoint in
# the VM subnet, so Coolify apps use the VNet while external clients
# (Cloudflare Hyperdrive) use the public endpoint. See docs/postgres-migration.md.

# Humans use the Entra admin group login; the server just requires a password
# at creation.
resource "random_password" "postgres_admin" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "azurerm_postgresql_flexible_server" "pub" {
  name                          = "${var.project_name}-postgres-pub"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = var.location
  version                       = "18"
  administrator_login           = "psqladmin"
  administrator_password        = random_password.postgres_admin.result
  sku_name                      = "B_Standard_B2s"
  storage_mb                    = 32768
  storage_tier                  = "P4"
  auto_grow_enabled             = false
  zone                          = "1"
  backup_retention_days         = 7
  geo_redundant_backup_enabled  = false
  public_network_access_enabled = true
  tags                          = local.common_tags

  authentication {
    active_directory_auth_enabled = true
    password_auth_enabled         = true
    tenant_id                     = data.azurerm_client_config.current.tenant_id
  }

  lifecycle {
    prevent_destroy = true
    # Azure never returns the password, so an imported server would always show
    # it as a change. Remove this line to rotate the password.
    ignore_changes = [administrator_password]
  }
}

resource "azurerm_postgresql_flexible_server_active_directory_administrator" "ti_ameciclo" {
  server_name         = azurerm_postgresql_flexible_server.pub.name
  resource_group_name = azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  object_id           = var.entra_admin_group_object_id
  principal_name      = "TI Ameciclo"
  principal_type      = "Group"
}

# Gives the VM a private IP for the server, resolved through the private DNS zone
resource "azurerm_private_endpoint" "postgres" {
  name                = "${var.project_name}-postgres-pub-pe"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  subnet_id           = azurerm_subnet.vm.id
  tags                = local.common_tags

  private_service_connection {
    name                           = "postgresql-pub"
    private_connection_resource_id = azurerm_postgresql_flexible_server.pub.id
    subresource_names              = ["postgresqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.postgres.id]
  }
}

# Firewall of the public endpoint. Hyperdrive does not publish a smaller egress
# range than Cloudflare's own, which every Cloudflare customer's Workers share,
# so TLS and the role's password are still the real barrier.
locals {
  postgres_firewall = merge(
    { for i, ip in var.postgres_allowed_ips : "allow-${i}" => { start = ip, end = ip } },
    var.postgres_allow_cloudflare ? {
      for i, cidr in local.cloudflare_ipv4_cidrs :
      "cloudflare-${i}" => { start = cidrhost(cidr, 0), end = cidrhost(cidr, -1) }
    } : {},
    var.postgres_allow_all_ips ? { allow-all = { start = "0.0.0.0", end = "255.255.255.255" } } : {},
  )
}

resource "azurerm_postgresql_flexible_server_firewall_rule" "pub" {
  for_each = local.postgres_firewall

  name             = each.key
  server_id        = azurerm_postgresql_flexible_server.pub.id
  start_ip_address = each.value.start
  end_ip_address   = each.value.end
}

resource "azurerm_postgresql_flexible_server_database" "pub" {
  for_each = toset(["strapi", "atlas", "ameciclo"])

  name      = each.key
  server_id = azurerm_postgresql_flexible_server.pub.id
  charset   = "UTF8"
  collation = "en_US.utf8"

  lifecycle {
    prevent_destroy = true
  }
}

# Extension allow-list. The value is the WHOLE list: read the current one before
# adding an extension and keep what is in it (see the root README).
resource "azurerm_postgresql_flexible_server_configuration" "extensions" {
  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.pub.id
  value     = "POSTGIS"
}

# PostGIS for cycling infrastructure geometry. Dropping it would take the
# geometry columns with it: to stop managing it, use a `removed` block with
# `destroy = false` instead of just deleting this resource.
resource "postgresql_extension" "ameciclo_postgis" {
  name     = "postgis"
  database = azurerm_postgresql_flexible_server_database.pub["ameciclo"].name

  depends_on = [azurerm_postgresql_flexible_server_configuration.extensions]

  lifecycle {
    prevent_destroy = true
  }
}
