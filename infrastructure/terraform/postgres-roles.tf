# Login roles, one per app, with a generated password and grants on one
# database. Removing an entry DROPS the role from the server.
# Read-only roles (`read_only = true`) get SELECT only.
locals {
  db_roles = {
    strapi   = { role = "strapi_user", database = "strapi", read_only = false }
    atlas    = { role = "atlas_user", database = "atlas", read_only = false }
    ameciclo = { role = "ameciclo", database = "ameciclo", read_only = false }
  }
}

resource "random_password" "db_role" {
  for_each = local.db_roles

  length  = 32
  special = false
}

resource "postgresql_role" "app" {
  for_each = local.db_roles

  name     = each.value.role
  login    = true
  password = random_password.db_role[each.key].result

  depends_on = [azurerm_postgresql_flexible_server_database.pub]
}

resource "postgresql_grant" "database" {
  for_each = local.db_roles

  role        = postgresql_role.app[each.key].name
  database    = each.value.database
  object_type = "database"
  privileges  = each.value.read_only ? ["CONNECT"] : ["CONNECT", "CREATE", "TEMPORARY"]
}

resource "postgresql_grant" "schema" {
  for_each = local.db_roles

  role        = postgresql_role.app[each.key].name
  database    = each.value.database
  schema      = "public"
  object_type = "schema"
  privileges  = each.value.read_only ? ["USAGE"] : ["USAGE", "CREATE"]
}

resource "postgresql_grant" "table" {
  for_each = local.db_roles

  role        = postgresql_role.app[each.key].name
  database    = each.value.database
  schema      = "public"
  object_type = "table"
  privileges  = each.value.read_only ? ["SELECT"] : ["SELECT", "INSERT", "UPDATE", "DELETE"]

  # Keep this. The apps own their tables, so those have no explicit grants and
  # the provider reads them as "no privileges". Its fix is REVOKE ALL on every
  # table followed by just the four privileges above, which would take TRUNCATE,
  # REFERENCES and TRIGGER from the owner and break the app's migrations. The
  # grant therefore only runs when a role is created.
  lifecycle {
    ignore_changes = [privileges]
  }
}
