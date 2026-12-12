output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "resource_group_id" {
  value = azurerm_resource_group.main.id
}

output "vnet_name" {
  value = azurerm_virtual_network.main.name
}

output "vnet_id" {
  value = azurerm_virtual_network.main.id
}

output "vm_subnet_id" {
  value = azurerm_subnet.vm.id
}

output "coolify_vm_id" {
  value = azurerm_linux_virtual_machine.coolify.id
}

output "coolify_vm_name" {
  value = azurerm_linux_virtual_machine.coolify.name
}

output "coolify_public_ip" {
  value = azurerm_public_ip.vm.ip_address
}

output "coolify_private_ip" {
  value = azurerm_network_interface.vm.private_ip_address
}

output "coolify_ssh_command" {
  value = "ssh azureuser@${azurerm_public_ip.vm.ip_address}"
}

output "storage_account_name" {
  value = azurerm_storage_account.main.name
}

output "storage_account_id" {
  value = azurerm_storage_account.main.id
}

output "storage_account_primary_blob_endpoint" {
  value = azurerm_storage_account.main.primary_blob_endpoint
}

output "storage_container_names" {
  value = [for c in azurerm_storage_container.main : c.name]
}

output "postgresql_pub_server_fqdn" {
  value = azurerm_postgresql_flexible_server.pub.fqdn
}

# App role passwords, e.g. `terraform output -raw strapi_pub_db_password`
output "strapi_pub_db_password" {
  value     = random_password.db_role["strapi"].result
  sensitive = true
}

output "atlas_pub_db_password" {
  value     = random_password.db_role["atlas"].result
  sensitive = true
}

output "ameciclo_pub_db_password" {
  value     = random_password.db_role["ameciclo"].result
  sensitive = true
}

output "ai_endpoint" {
  value = azurerm_cognitive_account.ai.endpoint
}

output "ai_deployment_name" {
  value = azurerm_cognitive_deployment.gpt_5_4_mini.name
}

# Tenant and client ID are not secrets
output "ameciclops_tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}

output "ameciclops_client_id" {
  value = azuread_application.ameciclops.client_id
}

output "ameciclops_client_secret" {
  value     = azuread_application_password.ameciclops.value
  sensitive = true
}
