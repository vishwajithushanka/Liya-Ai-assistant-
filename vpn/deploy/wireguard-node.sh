#!/usr/bin/env bash
# ------------------------------------------------------------------
# Lia VPN — provision a WireGuard exit node (Ubuntu 22.04 / 24.04, Debian 12)
#
#   sudo WG_PORT=51820 bash wireguard-node.sh
#
# What it does:
#   • installs wireguard-tools
#   • enables IPv4 forwarding and blocks IPv6 leaks at the node
#   • creates /etc/wireguard/<iface>.conf with NAT + forwarding rules
#   • starts and enables wg-quick@<iface>
#   • prints the node public key + endpoint to paste into nodes.json
#
# The Lia VPN agent adds and removes peers at runtime, so no [Peer]
# blocks are written here.
# ------------------------------------------------------------------
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
  echo "Run as root: sudo bash $0" >&2
  exit 1
fi

WG_IF=${WG_IF:-wg0}
WG_PORT=${WG_PORT:-51820}
WG_SUBNET=${WG_SUBNET:-10.66.0.0/24}
SERVER_ADDR=${SERVER_ADDR:-10.66.0.1/24}
WG_MTU=${WG_MTU:-1420}

CONF="/etc/wireguard/${WG_IF}.conf"
WAN_IF=$(ip -4 route show default | awk '{print $5; exit}')
if [[ -z "${WAN_IF}" ]]; then
  echo "Could not detect the default network interface" >&2
  exit 1
fi

echo "==> interface : ${WG_IF} (udp/${WG_PORT}) on ${WAN_IF}"
echo "==> subnet    : ${WG_SUBNET} (server ${SERVER_ADDR})"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq wireguard wireguard-tools iptables curl >/dev/null

echo "==> kernel tuning"
cat >/etc/sysctl.d/99-lia-vpn.conf <<EOF
net.ipv4.ip_forward = 1
net.ipv4.conf.all.src_valid_mark = 1
# Privacy: drop IPv6 outside the tunnel so clients cannot leak it.
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
EOF
sysctl --system >/dev/null

if [[ ! -f "${CONF}" ]]; then
  echo "==> generating server keys"
  umask 077
  mkdir -p /etc/wireguard
  PRIVATE_KEY=$(wg genkey)
  cat >"${CONF}" <<EOF
[Interface]
Address = ${SERVER_ADDR}
ListenPort = ${WG_PORT}
PrivateKey = ${PRIVATE_KEY}
MTU = ${WG_MTU}
SaveConfig = false

PostUp   = iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -j ACCEPT; iptables -t nat -A POSTROUTING -s ${WG_SUBNET} -o ${WAN_IF} -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -j ACCEPT; iptables -t nat -D POSTROUTING -s ${WG_SUBNET} -o ${WAN_IF} -j MASQUERADE
EOF
else
  echo "==> keeping existing ${CONF}"
fi

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  echo "==> opening udp/${WG_PORT} in ufw"
  ufw allow "${WG_PORT}"/udp >/dev/null
fi

echo "==> starting wg-quick@${WG_IF}"
systemctl enable "wg-quick@${WG_IF}" >/dev/null 2>&1 || true
systemctl restart "wg-quick@${WG_IF}"
sleep 1

PUBLIC_KEY=$(wg show "${WG_IF}" public-key)
EXIT_IP=$(curl -4 -s --max-time 6 https://api.ipify.org || echo "unknown")
HOST_IP=$(curl -4 -s --max-time 6 https://api.ipify.org || echo "YOUR_SERVER_IP")

cat <<EOF

────────────────────────────────────────────────────────────────
 Node is live ✅
────────────────────────────────────────────────────────────────
 interface      : ${WG_IF}
 listen port    : udp/${WG_PORT}
 exit IP        : ${EXIT_IP}
 server pubkey  : ${PUBLIC_KEY}

 Paste this into vpn/backend/nodes.json:

 {
   "id": "sg-sin",
   "country": "Singapore",
   "city": "Singapore",
   "flag": "🇸🇬",
   "ping": 38,
   "load": 20,
   "maxMbps": 300,
   "endpoint": "${HOST_IP}:${WG_PORT}",
   "publicKey": "${PUBLIC_KEY}",
   "exitIp": "${EXIT_IP}"
 }

 Open the UDP port in your cloud firewall / security group too.
 Then run the agent:  cd vpn/backend && npm start
────────────────────────────────────────────────────────────────
EOF
