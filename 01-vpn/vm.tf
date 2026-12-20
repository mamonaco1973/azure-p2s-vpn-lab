# ==============================================================================
# VM
# ==============================================================================
#
# The smallest sensible B-series VM, with no public IP. Its startup script
# asks the instance metadata service for its name, address and region once,
# then serves a page that also prints the source address of each request.
# ==============================================================================

resource "azurerm_network_interface" "vm" {
  name                = "azure-p2s-vpn-vm-nic"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.workload.id
    private_ip_address_allocation = "Dynamic"
  }
}

# Azure insists on an SSH key for a Linux VM. Nothing ever uses it: the VM
# takes port 80 only, so the key is made and thrown away.
resource "tls_private_key" "ssh" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "azurerm_linux_virtual_machine" "vm" {
  name                  = "azure-p2s-vpn-vm"
  location              = azurerm_resource_group.lab.location
  resource_group_name   = azurerm_resource_group.lab.name
  size                  = var.vm_size
  admin_username        = "ubuntu"
  network_interface_ids = [azurerm_network_interface.vm.id]
  tags                  = local.tags

  admin_ssh_key {
    username   = "ubuntu"
    public_key = tls_private_key.ssh.public_key_openssh
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "canonical"
    offer     = "ubuntu-26_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = filebase64("${path.module}/scripts/hello.sh")
}
