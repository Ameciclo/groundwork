# Dedicated identity for the Ameciclops Telegram agent. It must NOT reuse the
# human "TI Ameciclo" group: the agent gets its own service principal with the
# minimum role.
resource "azuread_application" "ameciclops" {
  display_name = "ameciclops-agent"
  description  = "Ameciclops Telegram DevOps agent (read-only)"
}

resource "azuread_service_principal" "ameciclops" {
  client_id = azuread_application.ameciclops.client_id
}

# Rotate by changing end_date (a new secret is issued and the old one removed),
# then update the Worker (run by a human, never by the agent):
#   terraform output -raw ameciclops_client_secret | wrangler secret put AZURE_CLIENT_SECRET
resource "azuread_application_password" "ameciclops" {
  application_id = azuread_application.ameciclops.id
  display_name   = "ameciclops-worker"
  end_date       = "2027-04-22T00:00:00Z"
}

resource "random_uuid" "ameciclops_reader" {}

# Reader on the production resource group only, nothing broader
resource "azurerm_role_assignment" "ameciclops_reader" {
  name                 = random_uuid.ameciclops_reader.result
  scope                = azurerm_resource_group.main.id
  role_definition_name = "Reader"
  principal_id         = azuread_service_principal.ameciclops.object_id
  principal_type       = "ServicePrincipal"
}
