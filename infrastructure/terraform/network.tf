resource "azurerm_resource_group" "main" {
  name     = "${var.project_name}-rg-prod"
  location = var.location
  tags     = local.common_tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_virtual_network" "main" {
  name                = "${var.project_name}-vnet"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  address_space       = ["10.10.0.0/16"]
  tags                = local.common_tags
}

# "k3s" in Azure names is historical: renaming would recreate the resources.
resource "azurerm_subnet" "vm" {
  name                 = "k3s-subnet"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.10.1.0/24"]

  service_endpoint {
    service = "Microsoft.Storage"
  }
}

resource "azurerm_network_security_group" "vm" {
  name                = "${var.project_name}-k3s-nsg"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  tags                = local.common_tags
}

locals {
  # Inbound TCP rules. `sources` limits the origin; without it, any IP.
  nsg_rules = {
    allow-ssh   = { priority = 1001, port = "22" }
    allow-https = { priority = 1002, port = "443" }
    allow-http  = { priority = 1003, port = "80" }

    # Staging Postgres in Coolify, from Cloudflare only
    allow-staging-postgres = { priority = 1010, port = "15432", sources = local.cloudflare_ipv4_cidrs }

    # Traccar (projeto DIM, Coolify): o app Traccar Client dos celulares envia a
    # posição pelo protocolo OsmAnd, em HTTP puro (sem criptografia). A origem é
    # qualquer IP, porque o celular muda de rede; quem autentica o aparelho é o
    # identificador dele, cadastrado no Traccar.
    allow-traccar-osmand = { priority = 1020, port = "5055" }
  }
}

resource "azurerm_network_security_rule" "inbound" {
  for_each = local.nsg_rules

  name                        = each.key
  resource_group_name         = azurerm_resource_group.main.name
  network_security_group_name = azurerm_network_security_group.vm.name
  priority                    = each.value.priority
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = each.value.port
  source_address_prefix       = try(each.value.sources, null) == null ? "*" : null
  source_address_prefixes     = try(each.value.sources, null)
  destination_address_prefix  = "*"
}

# Private DNS for the Postgres Private Endpoint
resource "azurerm_private_dns_zone" "postgres" {
  name                = "privatelink.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  name                 = "postgresql-vnet-link"
  private_dns_zone_id  = azurerm_private_dns_zone.postgres.id
  virtual_network_id   = azurerm_virtual_network.main.id
  registration_enabled = false
  tags                 = local.common_tags
}
