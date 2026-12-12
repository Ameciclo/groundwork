resource "azurerm_public_ip" "vm" {
  name                = "${var.project_name}-k3s-pip"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  sku_tier            = "Regional"
  ip_version          = "IPv4"
  tags                = local.common_tags

  lifecycle {
    prevent_destroy = true # DNS points at this IP
  }
}

resource "azurerm_network_interface" "vm" {
  name                = "${var.project_name}-k3s-nic"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  tags                = local.common_tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = azurerm_subnet.vm.id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.10.1.4"
    public_ip_address_id          = azurerm_public_ip.vm.id
    primary                       = true
  }
}

resource "azurerm_network_interface_security_group_association" "vm" {
  network_interface_id      = azurerm_network_interface.vm.id
  network_security_group_id = azurerm_network_security_group.vm.id
}

# Coolify VM: installs itself through cloud-init on first boot.
resource "azurerm_linux_virtual_machine" "coolify" {
  name                            = "${var.project_name}-coolify-vm"
  computer_name                   = "${var.project_name}-coolify"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = var.location
  size                            = "Standard_B4as_v2" # 4 vCPU, 16 GB RAM
  admin_username                  = "azureuser"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.vm.id]
  custom_data                     = base64encode(file("${path.module}/cloud-init.yaml"))
  tags                            = merge(local.common_tags, { Name = "Coolify" })

  admin_ssh_key {
    username   = "azureuser"
    public_key = var.admin_ssh_public_key
  }

  # Required by the AADSSHLoginForLinux extension
  identity {
    type = "SystemAssigned"
  }

  os_disk {
    name                 = "${var.project_name}-coolify-osdisk"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 128
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  lifecycle {
    prevent_destroy = true # Coolify's own database and app configs live on this disk
    # Both are only read at creation and changing either REPLACES the VM. Azure
    # never returns custom_data, so without this the imported VM would be
    # destroyed on the first apply.
    ignore_changes = [custom_data, admin_ssh_key]
  }
}

# Lets TI Ameciclo members `az ssh vm` with their own Azure AD identity
resource "azurerm_virtual_machine_extension" "aad_ssh" {
  name                       = "AADSSHLoginForLinux"
  virtual_machine_id         = azurerm_linux_virtual_machine.coolify.id
  publisher                  = "Microsoft.Azure.ActiveDirectory"
  type                       = "AADSSHLoginForLinux"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  tags                       = local.common_tags
}

resource "random_uuid" "vm_ssh_role_assignment" {}

resource "azurerm_role_assignment" "vm_ssh_admin_login" {
  name                 = random_uuid.vm_ssh_role_assignment.result
  scope                = azurerm_linux_virtual_machine.coolify.id
  role_definition_name = "Virtual Machine Administrator Login"
  principal_id         = var.entra_admin_group_object_id
  principal_type       = "Group"
}
