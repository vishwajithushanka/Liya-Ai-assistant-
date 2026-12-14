#!/usr/bin/env bash
# ------------------------------------------------------------------
# Lia VPN — install the control agent as a systemd service
#
#   sudo bash install-agent.sh
#
# Expects:
#   • Node.js 18+  (node --version)
#   • this repository checked out on the node (vpn/backend/server.js)
#
# The agent listens on 127.0.0.1:8787 by default. Put it behind
# Nginx/Caddy with TLS if the client must reach it over the internet,
# and always set AGENT_TOKEN.
# ------------------------------------------------------------------
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
  echo "Run as root: sudo bash $0" >&2
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js 18+ is required. Install it first (e.g. apt install nodejs npm)." >&2
  exit 1
fi

NODE_MAJOR=$(node -p "process.versions.node.split('.')[0]")
if [[ "${NODE_MAJOR}" -lt 18 ]]; then
  echo "Node.js ${NODE_MAJOR} found — please install 18 or newer." >&2
  exit 1
fi

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../backend" && pwd)"
DEST_DIR=/opt/lia-vpn-agent

echo "==> copying agent to ${DEST_DIR}"
mkdir -p "${DEST_DIR}/state"
cp "${SRC_DIR}/server.js" "${DEST_DIR}/server.js"
cp "${SRC_DIR}/package.json" "${DEST_DIR}/package.json"
[[ -f "${SRC_DIR}/nodes.json" ]] && cp "${SRC_DIR}/nodes.json" "${DEST_DIR}/nodes.json"
chmod 700 "${DEST_DIR}/state"

if [[ ! -f /etc/lia-vpn-agent.env ]]; then
  TOKEN=${AGENT_TOKEN:-$(head -c 32 /dev/urandom | base64 | tr -d '=+/' | cut -c1-40)}
  IFACE=${WG_IF:-wg0}
  PUBKEY=${WG_PUBLIC_KEY:-$(wg show "${IFACE}" public-key 2>/dev/null || true)}
  EXITIP=$(curl -4 -s --max-time 5 https://api.ipify.org || true)
  cat >/etc/lia-vpn-agent.env <<EOF
# Lia VPN agent configuration
PORT=8787
HOST=127.0.0.1
MODE=node
WG_IF=${IFACE}
WG_SUBNET=${WG_SUBNET:-10.66.0.0/24}
WG_ENDPOINT=${WG_ENDPOINT:-}
WG_PUBLIC_KEY=${PUBKEY}
WG_EXIT_IP=${EXITIP}
AGENT_TOKEN=${TOKEN}
ALLOWED_ORIGINS=*
STATE_FILE=${DEST_DIR}/state/peers.json
NODES_FILE=${DEST_DIR}/nodes.json
PEER_TTL_HOURS=24
EOF
  chmod 600 /etc/lia-vpn-agent.env
  echo "==> token: ${TOKEN}"
fi

cat >/etc/systemd/system/lia-vpn-agent.service <<EOF
[Unit]
Description=Lia VPN control agent
After=network-online.target wg-quick@${WG_IF:-wg0}.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${DEST_DIR}
EnvironmentFile=/etc/lia-vpn-agent.env
ExecStart=$(command -v node) ${DEST_DIR}/server.js
Restart=on-failure
RestartSec=3
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=full
ProtectHome=read-only
# wg(8) needs to talk to the kernel wireguard interface, nothing else
CapabilityBoundingSet=CAP_NET_ADMIN
AmbientCapabilities=CAP_NET_ADMIN

[Install]
WantedBy=multi-user.target
EOF

echo "==> enabling service"
systemctl daemon-reload
systemctl enable lia-vpn-agent >/dev/null 2>&1 || true
systemctl restart lia-vpn-agent
sleep 1
systemctl --no-pager --lines=12 status lia-vpn-agent || true

cat <<EOF

────────────────────────────────────────────────────────────────
 Agent installed ✅
────────────────────────────────────────────────────────────────
 health : curl -s http://127.0.0.1:8787/api/health
 token  : stored in /etc/lia-vpn-agent.env
 config : ${DEST_DIR}/nodes.json
 logs   : journalctl -u lia-vpn-agent -f

 If the browser client is on another machine, terminate TLS in
 front of the agent (Caddy/Nginx) and point the client at:
   https://vpn.example.com  (+ the same AGENT_TOKEN)
────────────────────────────────────────────────────────────────
EOF
