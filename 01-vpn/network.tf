# ==============================================================================
# NETWORK
# ==============================================================================
#
# The workload subnet has default outbound access turned off and no NAT
# gateway: the VM needs nothing from the internet (python3 is on the
# image), and the only way in is the VPN gateway.
# ==============================================================================

resource "azurerm_resource_group" "lab" {
  name     = "azure-p2s-vpn-rg"
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "lab" {
  name                = "azure-p2s-vpn-vnet"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  address_space       = [var.vnet_cidr]
  tags                = local.tags
}

resource "azurerm_subnet" "workload" {
  name                            = "workload-subnet"
  resource_group_name             = azurerm_resource_group.lab.name
  virtual_network_name            = azurerm_virtual_network.lab.name
  address_prefixes                = [var.workload_subnet]
  default_outbound_access_enabled = false
}

# The name is fixed: Azure only puts a VPN gateway in a subnet called
# GatewaySubnet.
resource "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet"
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = [var.gateway_subnet]
}

# ------------------------------------------------------------------------------
# Network security group: port 80 from VPN clients only
# ------------------------------------------------------------------------------
#
# The rule can name the client pool because the gateway does not NAT: the
# VM sees each client's own 172.16.201.x address.
#
# The deny rule matters. Azure's default AllowVnetInBound rule trusts the
# VirtualNetwork tag, and that tag includes the point-to-site pool, so
# without it port 80 would be open to the whole VNet as well.
# ------------------------------------------------------------------------------

resource "azurerm_network_security_group" "workload" {
  name                = "azure-p2s-vpn-workload-nsg"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  security_rule {
    name                       = "http-from-vpn-clients"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = var.client_pool
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "http-from-anywhere-else"
    priority                   = 200
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "workload" {
  subnet_id                 = azurerm_subnet.workload.id
  network_security_group_id = azurerm_network_security_group.workload.id

  # Azure locks the VNet while the gateway builds (~30 min), so the default
  # 30m create timeout can expire before the association gets its turn.
  timeouts {
    create = "60m"
  }
}
