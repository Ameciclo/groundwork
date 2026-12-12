# Azure AI Foundry account hosting the model used by the Ameciclops Telegram
# agent. Pay-per-token (GlobalStandard), no provisioned capacity.
resource "azurerm_cognitive_account" "ai" {
  name                          = var.project_name
  resource_group_name           = azurerm_resource_group.main.name
  location                      = var.location
  kind                          = "AIServices"
  sku_name                      = "S0"
  custom_subdomain_name         = var.project_name # https://<name>.cognitiveservices.azure.com
  public_network_access_enabled = true
  tags                          = local.common_tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_cognitive_deployment" "gpt_5_4_mini" {
  name                 = "gpt-5-4-mini"
  cognitive_account_id = azurerm_cognitive_account.ai.id

  model {
    format  = "OpenAI"
    name    = "gpt-5.4-mini"
    version = "2026-03-17"
  }

  # capacity is a rate-limit ceiling (thousands of tokens/min), not a cost
  sku {
    name     = "GlobalStandard"
    capacity = 50
  }
}
