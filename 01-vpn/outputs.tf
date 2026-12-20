# ==============================================================================
# OUTPUTS (read by the lab's scripts)
# ==============================================================================

output "resource_group" {
  value = azurerm_resource_group.lab.name
}

output "gateway_name" {
  value = azurerm_virtual_network_gateway.vpn.name
}

output "gateway_ip" {
  value = azurerm_public_ip.gateway.ip_address
}

output "vm_name" {
  value = azurerm_linux_virtual_machine.vm.name
}

output "vm_ip" {
  value = azurerm_linux_virtual_machine.vm.private_ip_address
}

output "vm_url" {
  value = "http://${azurerm_linux_virtual_machine.vm.private_ip_address}/"
}

output "nsg_name" {
  value = azurerm_network_security_group.workload.name
}

output "vnet_cidr" {
  value = var.vnet_cidr
}

output "client_pool" {
  value = var.client_pool
}

output "vpn_client_app_id" {
  value = local.vpn_client_app_id
}

output "tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}

# For the OpenVPN profile apply.sh builds (validate.sh's test only).
output "client_cert_pem" {
  value = tls_locally_signed_cert.client.cert_pem
}

output "client_key_pem" {
  value     = tls_private_key.client.private_key_pem
  sensitive = true
}
