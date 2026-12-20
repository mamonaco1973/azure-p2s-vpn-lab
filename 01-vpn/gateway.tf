# ==============================================================================
# VPN GATEWAY WITH POINT-TO-SITE
# ==============================================================================
#
# One gateway instance with one public IP (not active-active): a laptop
# needs one address to dial. VpnGw1AZ is the smallest SKU that does
# OpenVPN and Entra sign-in, and the AZ SKUs need a zone-redundant
# Standard public IP. Building the gateway is most of the lab's build time.
# ==============================================================================

resource "azurerm_public_ip" "gateway" {
  name                = "azure-p2s-vpn-gw-ip"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = local.tags
}

resource "azurerm_virtual_network_gateway" "vpn" {
  name                = "azure-p2s-vpn-gw"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  type          = "Vpn"
  vpn_type      = "RouteBased"
  sku           = var.gateway_sku
  generation    = "Generation1"
  active_active = false

  ip_configuration {
    name                          = "gw-ip"
    public_ip_address_id          = azurerm_public_ip.gateway.id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.gateway.id
  }

  # --------------------------------------------------------------------------
  # Point-to-site
  # --------------------------------------------------------------------------
  #
  # OpenVPN only: Entra sign-in works over nothing else. Both sign-in types
  # share the one client pool. The tenant, issuer and audience are what
  # the gateway checks in an Entra token: our tenant, issued by Entra, for
  # Microsoft's Azure VPN Client app.
  # --------------------------------------------------------------------------

  vpn_client_configuration {
    address_space        = [var.client_pool]
    vpn_client_protocols = ["OpenVPN"]
    vpn_auth_types       = ["AAD", "Certificate"]

    aad_tenant   = "https://login.microsoftonline.com/${data.azurerm_client_config.current.tenant_id}/"
    aad_issuer   = "https://sts.windows.net/${data.azurerm_client_config.current.tenant_id}/"
    aad_audience = local.vpn_client_app_id

    # Azure wants the root's public certificate as bare base64 DER: the PEM
    # body without its header, footer or line breaks.
    root_certificate {
      name = "azure-p2s-vpn-lab-root"
      public_cert_data = join("", [
        for l in split("\n", trimspace(tls_self_signed_cert.root.cert_pem)) :
        l if !startswith(l, "-----")
      ])
    }
  }
}
