#!/bin/bash
# ==============================================================================
# destroy.sh — tear down the Azure point-to-site VPN lab
#
# Everything the lab builds lives in one resource group, and Terraform owns
# it all. Deleting the gateway is most of the wait (about 10 minutes). The
# local VPN client package and OpenVPN profile go too: they name a gateway
# that no longer exists. A last check looks for the resource group and for
# anything else tagged lab=azure-p2s-vpn-lab.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
./check_env.sh > /dev/null
source ./lab-common.sh

echo "NOTE: Destroying the Azure point-to-site VPN lab."

cd 01-vpn
terraform init
terraform destroy -auto-approve
cd ..

rm -rf "${PKG_DIR}" "${PKG_DIR}.zip" "${OVPN}"

# ==============================================================================
# VERIFY
# ==============================================================================

echo "NOTE: Checking for anything the lab left behind."

# Azure's tag search lags a resource group delete by a minute or two, so a
# hit is only a leftover if it is still there after a few retries.
left=""
for _ in $(seq 1 12); do
  left=$(
    {
      if [[ "$(az group exists -n azure-p2s-vpn-rg)" == "true" ]]; then
        echo "azure-p2s-vpn-rg"
      fi
      az resource list --tag lab=azure-p2s-vpn-lab --query "[].id" -o tsv
    } 2>/dev/null | sed '/^$/d'
  )
  [[ -z "${left}" ]] && break
  sleep 15
done

if [[ -n "${left}" ]]; then
  echo "ERROR: Still present:"
  sed 's/^/       /' <<<"${left}"
  exit 1
fi

echo "NOTE: Teardown complete."
