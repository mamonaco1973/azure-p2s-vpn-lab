# ==============================================================================
# CERTIFICATES (for validate.sh's headless test only)
# ==============================================================================
#
# People sign in with Entra ID. The certificate path exists so validate.sh
# can connect from Linux with the openvpn CLI, which can't do an Entra
# sign-in. The gateway gets the root CA's public certificate; the client
# certificate and key go only into the local OpenVPN profile apply.sh writes.
# ==============================================================================

resource "tls_private_key" "root" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "root" {
  private_key_pem       = tls_private_key.root.private_key_pem
  is_ca_certificate     = true
  validity_period_hours = 8760

  subject {
    common_name  = "azure-p2s-vpn-lab root"
    organization = "azure-p2s-vpn-lab"
  }

  allowed_uses = ["cert_signing", "crl_signing", "digital_signature"]
}

resource "tls_private_key" "client" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_cert_request" "client" {
  private_key_pem = tls_private_key.client.private_key_pem

  subject {
    common_name  = "validate.azure-p2s-vpn-lab"
    organization = "azure-p2s-vpn-lab"
  }
}

resource "tls_locally_signed_cert" "client" {
  cert_request_pem      = tls_cert_request.client.cert_request_pem
  ca_private_key_pem    = tls_private_key.root.private_key_pem
  ca_cert_pem           = tls_self_signed_cert.root.cert_pem
  validity_period_hours = 8760

  allowed_uses = ["digital_signature", "key_encipherment", "client_auth"]
}
