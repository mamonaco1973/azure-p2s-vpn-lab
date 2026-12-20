#!/bin/bash
# ==============================================================================
# validate.sh — prove the point-to-site VPN end to end
# ------------------------------------------------------------------------------
# One numbered line per check, then a summary:
#   1. The VPN gateway is provisioned.
#   2. Point-to-site takes Entra ID and certificate sign-in.
#   3. Point-to-site runs OpenVPN, with the 172.16.201.0/24 client pool.
#   4. Entra sign-in is for this tenant and the Azure VPN Client app.
#   5. The VM is running.
#   6. The VM has no public IP.
#   7. The NSG lets port 80 in from the client pool only.
#   8. The Entra profile for the Azure VPN Client is written.
#   9. openvpn on this machine connects with the certificate profile.
#  10. Only the VNet goes through the tunnel.
#  11. curl to the VM's private IP answers "Hello from Azure" (the VM may
#      still be booting on a fresh build, so this retries).
#  12. The source the VM saw is this machine's own pool address: the
#      gateway does not NAT.
# Then it disconnects.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
source ./lab-common.sh

TOTAL=12
N=0
fail() {
  echo "FAIL"; echo "ERROR: $*" >&2
  vpn_disconnect; exit 1
}
step() { N=$((N + 1)); printf '%2d. %-56s' "${N}" "$1"; }
pass() { echo "PASS${1:+  $1}"; }

trap vpn_disconnect EXIT

RG=$(tf_out resource_group 2>/dev/null || true)
[[ -n "${RG}" ]] || { echo "ERROR: No resource_group output. Run ./apply.sh first."; exit 1; }
GW=$(tf_out gateway_name)
VM=$(tf_out vm_name)
VM_IP=$(tf_out vm_ip)
URL=$(tf_out vm_url)
NSG=$(tf_out nsg_name)
POOL=$(tf_out client_pool)
APP=$(tf_out vpn_client_app_id)
TENANT=$(tf_out tenant_id)

# in_pool ADDRESS: true if ADDRESS is inside the client pool.
in_pool() {
  python3 -I -c 'import ipaddress, sys
sys.exit(0 if ipaddress.ip_address(sys.argv[1]) in ipaddress.ip_network(sys.argv[2]) else 1)' \
    "$1" "${POOL}" 2>/dev/null
}

[[ -f "${OVPN}" && -n "$(entra_profile)" ]] || make_profiles

echo ""
echo "============================================================"
echo "Azure Point-to-Site VPN Lab - Validation Output"
echo "============================================================"
echo ""

# ------------------------------------------------------------------------------
# The gateway, as Azure sees it
# ------------------------------------------------------------------------------

gw=$(az network vnet-gateway show -g "${RG}" -n "${GW}" -o json)
p2s='.vpnClientConfiguration'

step "VPN gateway is provisioned"
s=$(jq -r '.provisioningState' <<<"${gw}")
[[ "${s}" == "Succeeded" ]] || fail "Gateway is '${s}'."
pass "($(jq -r '.sku.name' <<<"${gw}"))"

step "Point-to-site sign-in: Entra ID and certificate"
s=$(jq -r "${p2s}.vpnAuthenticationTypes | sort | join(\" + \")" <<<"${gw}")
[[ "${s}" == "AAD + Certificate" ]] || fail "Sign-in types are '${s}'."
pass

step "Point-to-site protocol OpenVPN, pool ${POOL}"
proto=$(jq -r "${p2s}.vpnClientProtocols | join(\",\")" <<<"${gw}")
pool=$(jq -r "${p2s}.vpnClientAddressPool.addressPrefixes | join(\",\")" <<<"${gw}")
[[ "${proto}" == "OpenVPN" && "${pool}" == "${POOL}" ]] \
  || fail "Protocols '${proto}', pool '${pool}'."
pass

step "Entra sign-in: this tenant, Azure VPN Client app"
aud=$(jq -r "${p2s}.aadAudience" <<<"${gw}")
iss=$(jq -r "${p2s}.aadIssuer" <<<"${gw}")
[[ "${aud}" == "${APP}" && "${iss}" == *"/${TENANT}/" ]] \
  || fail "Audience '${aud}', issuer '${iss}'."
pass

# ------------------------------------------------------------------------------
# The VM and its NSG
# ------------------------------------------------------------------------------

step "VM is running"
s=$(az vm get-instance-view -g "${RG}" -n "${VM}" \
  --query "instanceView.statuses[?starts_with(code, 'PowerState/')].displayStatus | [0]" -o tsv)
[[ "${s}" == "VM running" ]] || fail "VM is '${s}'."
pass

step "VM has no public IP"
pub=$(az vm list-ip-addresses -g "${RG}" -n "${VM}" \
  --query "[0].virtualMachine.network.publicIpAddresses | length(@)" -o tsv)
[[ "${pub}" == "0" ]] || fail "VM has ${pub} public IP(s)."
pass "(${VM_IP} only)"

step "NSG: port 80 from ${POOL} only"
rules=$(az network nsg rule list -g "${RG}" --nsg-name "${NSG}" -o json)
allow=$(jq -r '[.[] | select(.access == "Allow" and .destinationPortRange == "80")
  | .sourceAddressPrefix] | join(",")' <<<"${rules}")
deny=$(jq -r '[.[] | select(.access == "Deny" and .destinationPortRange == "80"
  and .sourceAddressPrefix == "*")] | length' <<<"${rules}")
[[ "${allow}" == "${POOL}" && "${deny}" == "1" ]] \
  || fail "Port 80 allowed from '${allow}', catch-all denies: ${deny}."
pass

# ------------------------------------------------------------------------------
# The client side, from this machine
# ------------------------------------------------------------------------------

step "Entra profile for the Azure VPN Client is written"
xml=$(entra_profile || true)
[[ -n "${xml}" ]] && grep -q "${APP}" "${xml}" \
  || fail "No Entra profile naming the Azure VPN Client app in ${PKG_DIR}."
pass

step "openvpn connects with the certificate profile"
vpn_connect || { vpn_log | tail -20 >&2; fail "No tunnel after 90 seconds."; }
CLIENT_IP=$(vpn_log | sed -n 's/.*ifconfig \([0-9.]*\) .*/\1/p' | tail -1)
[[ -n "${CLIENT_IP}" ]] && in_pool "${CLIENT_IP}" \
  || fail "Tunnel address '${CLIENT_IP}' is not in ${POOL}."
pass "(got ${CLIENT_IP})"

step "Only the VNet goes through the tunnel"
dev=$(ip route get "${VM_IP}" | sed -n 's/.* dev \([^ ]*\).*/\1/p')
def=$(ip route get 1.1.1.1 | sed -n 's/.* dev \([^ ]*\).*/\1/p')
[[ "${dev}" == tun* && "${def}" != tun* ]] \
  || fail "VM via '${dev}', internet via '${def}'."
pass "(${dev})"

step "curl ${URL} says Hello from Azure"
page=""
for _ in $(seq 1 30); do
  page=$(curl -s -m 5 "${URL}" || true)
  [[ "${page}" == "Hello from Azure"* ]] && break
  sleep 10
done
[[ "${page}" == "Hello from Azure"* ]] || fail "No answer from ${URL} in 5 minutes."
pass

step "VM saw this machine's own pool address, no NAT"
SEEN=$(sed -n 's/^You came from: *//p' <<<"${page}")
[[ "${SEEN}" == "${CLIENT_IP}" ]] && in_pool "${SEEN}" \
  || fail "VM saw '${SEEN}'; this machine is '${CLIENT_IP}' in ${POOL}."
pass "(${SEEN})"

vpn_disconnect

# ------------------------------------------------------------------------------
# Summary
# ------------------------------------------------------------------------------

echo ""
echo "The VM's reply, through the VPN:"
echo ""
sed 's/^/    /' <<<"${page}"
echo ""
echo "Private URL:     ${URL}"
echo "Entra profile:   ${xml}"
echo "Client got:      ${CLIENT_IP} (from ${POOL})"
echo "VM saw:          ${SEEN}"
echo ""
echo "All ${TOTAL} checks passed."
