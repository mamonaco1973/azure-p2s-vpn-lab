# Azure Point-to-Site VPN: Reach a Private VM From Your Laptop

**Point-to-site (P2S) VPN** is the remote-access side of Azure VPN Gateway.
A laptop runs the **Azure VPN Client**, signs in with its **Microsoft Entra
ID** account, and reaches VMs in a VNet by their **private IPs**, with no
public IP, Bastion or jump box.

This lab builds the smallest version that proves it: one VNet, one VM with
no public IP, and a VPN gateway with point-to-site turned on. You import
one profile into the Azure VPN Client, sign in, connect, and `curl` the
VM's private IP.

| | |
|---|---|
| Network | VNet **10.0.0.0/16**: workload subnet **10.0.1.0/24** (no outbound access, no NAT) and the **GatewaySubnet** |
| VM | **Standard_B1s**, Ubuntu 26.04, **no public IP**, `Hello from Azure` on port 80 |
| VPN gateway | **VpnGw1AZ**, Generation1, one zone-redundant Standard public IP, not active-active |
| Point-to-site | **OpenVPN** (TCP 443), client pool **172.16.201.0/24** |
| Sign-in | **Microsoft Entra ID**, with Microsoft's own Azure VPN Client app (no app registration, no admin consent); also **certificate** |
| NSG | port 80 from **172.16.201.0/24** only |

The certificate sign-in is there only so `validate.sh` can connect headless
from Linux with the `openvpn` CLI, which can't do an Entra sign-in.

It uses **Terraform** and a few shell scripts to build, prove and tear down
the lab.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="architecture-dark.svg">
  <img alt="A laptop signs in to Microsoft Entra ID with the Azure VPN Client, then connects over TCP 443 (OpenVPN) to an Azure VPN gateway (VpnGw1AZ, point-to-site) in the VNet's GatewaySubnet and gets an address from 172.16.201.0/24. Only the VNet's 10.0.0.0/16 route goes through the tunnel. The gateway routes the laptop's traffic without NAT to a VM with no public IP serving port 80, so the VM sees the laptop's own 172.16.201.x address, and the subnet's NSG allows port 80 from that pool only." src="architecture-light.svg">
</picture>

Regenerate the diagrams with `python make_diagram.py`.

## The hook: the VM sees your laptop

The VM's page prints the address each request came from. Connect, and the
gateway hands your laptop an address from **172.16.201.0/24**:

```
$ curl http://10.0.1.4/
Hello from Azure
VM:          azure-p2s-vpn-vm
Private IP:  10.0.1.4
Region:      eastus
You came from: 172.16.201.2
```

**172.16.201.2 is your laptop.** Azure's VPN gateway **routes** point-to-site
traffic; it doesn't NAT it. The VM sees each client's own pool address, and
the VNet knows how to send the reply back to it.

That is the **opposite of AWS Client VPN**, which source-NATs every client
to the address of its own network interface in the subnet, so an AWS
server only ever sees the VPN endpoint. What it means here:

* **Rules can name the client pool.** This lab's NSG allows port 80 from
  172.16.201.0/24, and that rule really is what lets you in.
* **Server logs see individual clients.** Each connected laptop has its
  own pool address while it is connected.
* **The pool must not overlap anything the VNet routes to**, because it
  is routed, not hidden behind the gateway.

`validate.sh` checks this every time: the address the VM reports must be
the one the tunnel gave this machine, inside 172.16.201.0/24.

**Watch the default NSG rules.** Azure's built-in `AllowVnetInBound` rule
trusts the `VirtualNetwork` service tag, and that tag includes the
point-to-site pool. Without the lab's explicit deny rule (priority 200,
port 80 from anywhere), port 80 would be open to the whole VNet as well as
to the VPN clients.

## How the pieces fit

1. **VPN gateway.** VpnGw1AZ is the smallest SKU that does OpenVPN and
   Entra sign-in (the non-AZ SKUs were retired in September 2026). It
   needs a zone-redundant Standard public IP and lives in the VNet's
   `GatewaySubnet`. Azure takes about **30 minutes** to build it.
2. **Point-to-site.** OpenVPN only, because Entra sign-in works over nothing
   else. Clients get addresses from 172.16.201.0/24, and the gateway pushes
   the VNet's 10.0.0.0/16 as their only route: the laptop's other traffic
   doesn't go through Azure.
3. **Entra sign-in.** The gateway checks three things in the token:
   * **tenant:** `https://login.microsoftonline.com/<tenant id>/`, the
     tenant Terraform runs in;
   * **issuer:** `https://sts.windows.net/<tenant id>/`;
   * **audience:** `c632b3df-fb67-4d84-bdcf-b95ad541b5c8`, the
     Microsoft-registered Azure VPN Client app. Using it means no app
     registration of your own and no admin consent.
4. **Certificate sign-in.** Terraform's `tls` provider makes a root CA and
   one client certificate. The gateway gets the root's public certificate;
   the client certificate and key go only into the local OpenVPN profile.
5. **VM.** No public IP, and a subnet with default outbound access turned
   off. Its startup script writes a small `python3` web server (Python is
   already on the Ubuntu image) that asks the instance metadata service
   for its name, address and region and prints them with the caller's
   address.
6. **Client package.** After Terraform, `apply.sh` asks the gateway for its
   VPN client package (`az network vnet-gateway vpn-client generate`) and
   unpacks it into `vpn-client/` (git-ignored):
   * `AzureVPN/azurevpnconfig_aad.xml`, **the profile you import** into the
     Azure VPN Client. It names the gateway, tenant and audience, and holds
     no secrets.
   * `OpenVPN/vpnconfig_cert.ovpn`, which `apply.sh` fills in with the
     client certificate and key as `validate-cert.ovpn` (git-ignored,
     mode 0600) for `validate.sh`.

## Validate

`validate.sh` checks the gateway's point-to-site settings as Azure reports
them, the VM and its NSG, then connects from the machine that built the lab
with the `openvpn` CLI and the certificate profile, curls the VM by its
private IP, and disconnects. Real output:

```
============================================================
Azure Point-to-Site VPN Lab - Validation Output
============================================================

 1. VPN gateway is provisioned                              PASS  (VpnGw1AZ)
 2. Point-to-site sign-in: Entra ID and certificate         PASS
 3. Point-to-site protocol OpenVPN, pool 172.16.201.0/24    PASS
 4. Entra sign-in: this tenant, Azure VPN Client app        PASS
 5. VM is running                                           PASS
 6. VM has no public IP                                     PASS  (10.0.1.4 only)
 7. NSG: port 80 from 172.16.201.0/24 only                  PASS
 8. Entra profile for the Azure VPN Client is written       PASS
 9. openvpn connects with the certificate profile           PASS  (got 172.16.201.2)
10. Only the VNet goes through the tunnel                   PASS  (tun0)
11. curl http://10.0.1.4/ says Hello from Azure             PASS
12. VM saw this machine's own pool address, no NAT          PASS  (172.16.201.2)

The VM's reply, through the VPN:

    Hello from Azure
    VM:          azure-p2s-vpn-vm
    Private IP:  10.0.1.4
    Region:      eastus
    You came from: 172.16.201.2

Private URL:     http://10.0.1.4/
Entra profile:   /home/you/azure-p2s-vpn-lab/vpn-client/AzureVPN/azurevpnconfig_aad.xml
Client got:      172.16.201.2 (from 172.16.201.0/24)
VM saw:          172.16.201.2

All 12 checks passed.
```

## Connect from your laptop

**Windows:** install the
[Azure VPN Client](https://apps.microsoft.com/detail/9np355qt2sqb) from
the Microsoft Store. Then:

1. Copy `vpn-client/AzureVPN/azurevpnconfig_aad.xml` to the laptop.
2. In the Azure VPN Client, **+ → Import**, pick the file, **Save**.
3. **Connect**, and sign in with an account in the lab's tenant. A
   personal Microsoft account (Outlook, Gmail-backed and so on) that is a
   guest in the tenant works: this lab was tested with one.
4. In PowerShell, use `curl.exe` (plain `curl` is PowerShell's alias for
   something else):

   ```
   curl.exe http://10.0.1.4/
   ```

Use the private URL `validate.sh` printed. The last line of the reply is
your laptop's own 172.16.201.x address.

The Azure VPN Client is also on macOS, Linux (Ubuntu) and iOS/Android, and
imports the same file.

## Prerequisites

* [Terraform](https://developer.hashicorp.com/terraform/install) 1.5 or
  newer.
* The [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli)
  and a service principal in `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`,
  `ARM_SUBSCRIPTION_ID` and `ARM_TENANT_ID` (Contributor on the
  subscription). `check_env.sh` logs the CLI in with it, and Terraform's
  azurerm provider reads the same variables. The region is eastus
  (`location` in `01-vpn/main.tf`).
* `jq`, `curl`, `unzip` and `python3`.
* For `validate.sh`'s end-to-end test on the build machine: **`openvpn`**
  (`sudo apt install openvpn`) and **`sudo`**, which openvpn needs to make
  its tunnel device and add the route.
* To connect from a laptop: the **Azure VPN Client** on Windows (or macOS),
  and an account in the subscription's Entra tenant.
* Quota for one **Standard_B1s** (the BS family) in eastus. New
  subscriptions often have none for the newer v2 B-series families, which
  is why the lab uses B1s.

## Download

```bash
git clone https://github.com/mamonaco1973/azure-p2s-vpn-lab.git
cd azure-p2s-vpn-lab
```

## Deploy

```bash
./apply.sh
```

`apply.sh` runs `check_env.sh`, builds everything with Terraform, downloads
the VPN client package, builds the OpenVPN profile, then runs
`validate.sh`. It prints the path of the Entra profile to import.

**It takes about 33 minutes, and the VPN gateway is nearly all of it**
(31m34s of 32m59s from scratch in testing). Azure won't change the VNet while the gateway is
being built, so the VM and the NSG association wait for it too.

## Teardown

```bash
./destroy.sh
```

Terraform deletes everything, the gateway taking most of the time (11m25s of 12m37s in testing). The script then removes the local client package and OpenVPN
profile, which name a gateway that no longer exists, and checks that
nothing is left: the resource group, and anything tagged
`lab=azure-p2s-vpn-lab`.

## Cost

About **$0.23 an hour** while it is up, roughly $5.50 a day: list prices,
December 2026, eastus.

| Item | Per hour |
|---|---|
| VPN gateway, VpnGw1AZ | $0.21 |
| VM, Standard_B1s | ~$0.010 |
| Public IP, Standard, static | ~$0.005 |
| OS disk, 30 GB Standard HDD | ~$0.002 |
| Point-to-site connection, per connected client | $0.01 |

The gateway is billed from the moment it exists, connected or not.
Destroy the lab when you are done.

## Files

| File | What it does |
|---|---|
| `check_env.sh` | Checks the tools, logs the Azure CLI in with the service principal |
| `apply.sh` | Builds the lab, downloads the client package, runs `validate.sh` |
| `validate.sh` | Gateway, P2S, VM and NSG checks; connects with openvpn, curls the VM, checks who it saw |
| `destroy.sh` | Tears it all down and checks for leftovers |
| `lab-common.sh` | Terraform outputs, the client package and OpenVPN profile, starting and stopping openvpn |
| `01-vpn/main.tf` | Provider, tags and variables (region, address ranges, sizes) |
| `01-vpn/network.tf` | Resource group, VNet, subnets, NSG |
| `01-vpn/vm.tf` | The VM |
| `01-vpn/certs.tf` | Root CA and client certificate for the headless test |
| `01-vpn/gateway.tf` | Public IP and VPN gateway with point-to-site |
| `01-vpn/scripts/hello.sh` | Startup script: the "Hello from Azure" server |
| `make_diagram.py` | Draws `architecture-{light,dark}.svg` |

## Notes from building it

* **No NAT: the VM sees 172.16.201.x.** See
  [the hook](#the-hook-the-vm-sees-your-laptop).
* **`AllowVnetInBound` covers the VPN clients.** The `VirtualNetwork` tag
  includes the point-to-site pool, so "allow 80 from the pool" alone
  restricts nothing; the deny rule below it does.
* **Guest Microsoft accounts can sign in.** The tenant's owner here is a
  personal Microsoft account, which shows up in Entra as a `#EXT#` guest.
  It signed in to the Azure VPN Client and connected without any extra
  setup: the client asks the lab's own tenant for the token.
* **Two sign-in types, two profiles.** With Entra and certificate both on,
  the client package has `azurevpnconfig_aad.xml` and
  `azurevpnconfig_cert.xml`. Import the `_aad` one.
* **The client package is a Windows zip.** `unzip` warns about its
  backslash paths and exits 1, though it extracts it correctly.
* **Azure's OpenVPN profile needs two edits for OpenVPN 2.6 and newer.**
  Uncomment its `disable-dco` line, as its own comment says. OpenVPN 2.7
  also warns that `persist-key` is deprecated, so the lab drops that line.
* **The VNet is locked while the gateway builds.** The VM and the NSG
  association started at the same time as the gateway and finished with
  it, half an hour later.
* **v2 B-series quota.** The first build asked for a Standard_B2ats_v2 and
  failed: the subscription's `standardBasv2Family` quota was 0. B1s, in the
  older BS family, had quota.
