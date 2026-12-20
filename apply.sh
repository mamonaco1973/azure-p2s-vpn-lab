#!/bin/bash
# ==============================================================================
# apply.sh — build the Azure point-to-site VPN lab
#
# 01-vpn: resource group, VNet, VM, NSG, certificates and the VPN gateway
#         with point-to-site (Entra ID and certificate sign-in).
#
# Then downloads the gateway's VPN client package (the Entra profile for
# the Azure VPN Client, and the OpenVPN profile validate.sh fills in with
# its certificate) and runs validate.sh.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
./check_env.sh
source ./lab-common.sh

start=$(date +%s)

# ==============================================================================
# BUILD
# ==============================================================================
#
# The VPN gateway is nearly all of the time: Azure takes 20 to 30 minutes
# to build one.
# ==============================================================================

echo "NOTE: Building the VNet, the VM and the VPN gateway (about 30 minutes)."

cd 01-vpn
terraform init
terraform apply -auto-approve
cd ..

secs=$(( $(date +%s) - start ))
printf 'NOTE: Infrastructure build complete in %dm%02ds.\n' $((secs / 60)) $((secs % 60))

# ==============================================================================
# VPN CLIENT PROFILES
# ==============================================================================

echo "NOTE: Downloading the VPN client package from the gateway."
make_profiles
echo "NOTE: Azure VPN Client profile: $(entra_profile)"

# ==============================================================================
# VALIDATE
# ==============================================================================

./validate.sh
