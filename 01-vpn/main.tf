# ==============================================================================
# AZURE POINT-TO-SITE VPN LAB
# ==============================================================================
#
# A laptop joins a private VNet with Azure VPN Gateway's point-to-site VPN
# and reaches a VM by its private IP. The VM has no public IP and no way
# out: the VPN is the only way in.
#
#   VNet 10.0.0.0/16     workload subnet 10.0.1.0/24, GatewaySubnet
#   VM                   "Hello from Azure" on port 80, echoing who asked
#   VPN gateway          VpnGw1AZ, point-to-site over OpenVPN, clients get
#                        addresses from 172.16.201.0/24
#
# Two ways to sign in, both on the one gateway:
#   Microsoft Entra ID   what a person uses: the Azure VPN Client signs in
#                        with their account
#   Certificate          only so validate.sh can connect headless from
#                        Linux with the openvpn CLI
# ==============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    tls = {
      source = "hashicorp/tls"
    }
  }
}

# Credentials come from ARM_CLIENT_ID and friends, the same as check_env.sh.
provider "azurerm" {
  features {}
}

# The tenant Entra sign-in is checked against: the one Terraform runs in.
data "azurerm_client_config" "current" {}

locals {
  lab = "azure-p2s-vpn-lab"

  # Every resource that takes tags carries the lab's name, so a portal
  # search for it finds the whole lab.
  tags = { lab = local.lab }

  # Microsoft's own app registration for the Azure VPN Client. Using it
  # means no app of our own and no admin consent.
  vpn_client_app_id = "c632b3df-fb67-4d84-bdcf-b95ad541b5c8"
}

# ------------------------------------------------------------------------------
# Variables
# ------------------------------------------------------------------------------

variable "location" {
  description = "Azure region for everything."
  type        = string
  default     = "eastus"
}

variable "vnet_cidr" {
  description = "VNet address space, pushed to VPN clients as their route."
  type        = string
  default     = "10.0.0.0/16"
}

variable "workload_subnet" {
  description = "Subnet for the VM."
  type        = string
  default     = "10.0.1.0/24"
}

variable "gateway_subnet" {
  description = "GatewaySubnet for the VPN gateway (/27 is Azure's advice)."
  type        = string
  default     = "10.0.255.0/27"
}

variable "client_pool" {
  description = "Addresses handed to VPN clients. Must not overlap the VNet."
  type        = string
  default     = "172.16.201.0/24"
}

variable "gateway_sku" {
  description = "VPN gateway SKU. The non-AZ SKUs (VpnGw1-5) were retired in September 2026."
  type        = string
  default     = "VpnGw1AZ"
}

variable "vm_size" {
  description = "VM size: the smallest B-series with 1 GB, which Ubuntu needs. (The v2 B-series families often have no quota on new subscriptions.)"
  type        = string
  default     = "Standard_B1s"
}
