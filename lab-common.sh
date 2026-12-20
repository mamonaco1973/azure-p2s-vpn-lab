# ==============================================================================
# lab-common.sh — helpers sourced by the lab's scripts
#
#   tf_out          read a Terraform output from 01-vpn
#   make_profiles   download the gateway's VPN client package and build the
#                   OpenVPN profile validate.sh uses
#   vpn_connect     start the openvpn CLI with that profile, wait for it
#   vpn_disconnect  stop it again
#
# openvpn needs root to create its tun device and add the VNet route, so it
# runs under sudo. Its pid and log go in a private temp folder.
# ==============================================================================

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="${LAB_DIR}/vpn-client"
OVPN="${LAB_DIR}/validate-cert.ovpn"

tf_out() { terraform -chdir="${LAB_DIR}/01-vpn" output -raw "$1"; }

# ------------------------------------------------------------------------------
# make_profiles
# ------------------------------------------------------------------------------
#
# The package is a zip behind a short-lived link. It holds the Entra profile
# for the Azure VPN Client (no secrets: just the gateway, tenant and
# audience) and an OpenVPN profile with blanks where a client certificate
# and key go. The blanks are filled from Terraform's client certificate.
#
# Three template lines change. "disable-dco" is commented out; Microsoft's
# note says to uncomment it for OpenVPN 2.6 and newer, whose kernel data
# channel doesn't handle the gateway's TCP. "log openvpn.log" goes, so the
# log lands where vpn_connect asks. "persist-key" goes: OpenVPN 2.7 always
# does it and prints a deprecation warning for the line.
# ------------------------------------------------------------------------------

make_profiles() {
  local rg gw url tmpl
  rg=$(tf_out resource_group)
  gw=$(tf_out gateway_name)

  url=$(az network vnet-gateway vpn-client generate -g "${rg}" -n "${gw}" -o tsv)
  rm -rf "${PKG_DIR}"
  mkdir -p "${PKG_DIR}"
  curl -sSf -o "${PKG_DIR}.zip" "${url}"
  # The zip is built on Windows: unzip warns about its backslash paths
  # (exit 1) but extracts it correctly.
  unzip -q -o "${PKG_DIR}.zip" -d "${PKG_DIR}" 2>/dev/null || [[ $? -eq 1 ]]
  rm -f "${PKG_DIR}.zip"

  tmpl=$(find "${PKG_DIR}/OpenVPN" -name '*.ovpn' | head -1)
  [[ -n "${tmpl}" ]] || { echo "ERROR: No OpenVPN profile in the package." >&2; return 1; }

  ( umask 077
    CERT="$(tf_out client_cert_pem)" KEY="$(tf_out client_key_pem)" \
      python3 -I -c '
import os, sys
t = open(sys.argv[1]).read()
t = t.replace("$CLIENTCERTIFICATE", os.environ["CERT"].strip())
t = t.replace("$PRIVATEKEY", os.environ["KEY"].strip())
t = t.replace("#disable-dco", "disable-dco")
t = "\n".join(l for l in t.split("\n") if not l.startswith(("log ", "persist-key")))
open(sys.argv[2], "w").write(t)
' "${tmpl}" "${OVPN}" )
}

# entra_profile: path of the Azure VPN Client's Entra profile. With two
# sign-in types the package has one profile per type; this is the Entra one.
entra_profile() {
  local f="${PKG_DIR}/AzureVPN/azurevpnconfig_aad.xml"
  [[ -f "${f}" ]] && echo "${f}"
}

# ------------------------------------------------------------------------------
# openvpn
# ------------------------------------------------------------------------------

VPN_RUN=""

# vpn_connect: returns 0 once the tunnel is up (up to 90 s), else 1.
vpn_connect() {
  VPN_RUN=$(mktemp -d)
  sudo openvpn --config "${OVPN}" --daemon azure-p2s-vpn-lab \
    --writepid "${VPN_RUN}/pid" --log "${VPN_RUN}/log" || return 1
  for _ in $(seq 1 45); do
    if sudo grep -q "Initialization Sequence Completed" "${VPN_RUN}/log" 2>/dev/null; then
      return 0
    fi
    sleep 2
  done
  return 1
}

# vpn_log: the openvpn log so far (root-owned, hence sudo).
vpn_log() { [[ -n "${VPN_RUN}" ]] && sudo cat "${VPN_RUN}/log" 2>/dev/null || true; }

# vpn_disconnect: safe to call twice, or when nothing was started.
vpn_disconnect() {
  [[ -n "${VPN_RUN}" ]] || return 0
  if sudo test -f "${VPN_RUN}/pid"; then
    sudo kill "$(sudo cat "${VPN_RUN}/pid")" 2>/dev/null || true
    sleep 2
  fi
  sudo rm -rf "${VPN_RUN}"
  VPN_RUN=""
}
