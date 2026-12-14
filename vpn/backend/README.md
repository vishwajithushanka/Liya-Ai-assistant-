# Lia VPN agent

Zero-dependency Node.js (≥18) service that turns WireGuard into a callable API.
It generates keys, allocates tunnel IPs, adds/removes peers with `wg(8)` and
reads real transfer counters. **No access log, no private keys at rest.**

```bash
node server.js                 # node mode, needs wg + CAP_NET_ADMIN
DRY_RUN=1 node server.js       # API only, no wg calls (dev / UI testing)
MODE=coordinator node server.js
```

## Environment

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` / `HOST` | `8787` / `127.0.0.1` | listen address |
| `MODE` | `node` | `node` runs the tunnel, `coordinator` proxies to nodes |
| `AGENT_TOKEN` | *(empty)* | bearer token required for connect/disconnect/usage |
| `ALLOWED_ORIGINS` | `*` | comma list of allowed CORS origins |
| `WG_IF` | `wg0` | WireGuard interface |
| `WG_SUBNET` | `10.66.0.0/24` | client address pool (server = `.1`) |
| `WG_ENDPOINT` | *(empty)* | `host:port` clients dial |
| `WG_PUBLIC_KEY` | *(empty)* | this node's public key (from `wg show wg0 public-key`) |
| `WG_EXIT_IP` | *(empty)* | public IP clients should see |
| `WG_DNS` | `1.1.1.1,1.0.0.1` | DNS pushed into client configs |
| `MTU_SAVER` / `MTU_DEFAULT` | `1280` / `1420` | MTU for Data Saver / normal |
| `PEER_TTL_HOURS` | `24` | peer lifetime, auto-removed afterwards |
| `NODES_FILE` | `nodes.json` | country list (see `nodes.example.json`) |
| `STATE_FILE` | `state/peers.json` | minimal peer metadata |
| `RATE_LIMIT` | `80` | requests per minute per source |
| `DRY_RUN` | `0` | set `1` to skip all `wg` calls |

## HTTP API

All device-scoped calls need an `x-device-id` header (the client sends a random
UUID it stores locally) and `authorization: Bearer <AGENT_TOKEN>` when a token is
configured.

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/health` | mode, iface, peer counts, exit IP |
| `GET` | `/api/nodes` | countries served by this agent |
| `POST` | `/api/connect` | `{ node, protocol, dataSaver }` → tunnel IP + WireGuard config |
| `POST` | `/api/disconnect` | removes the caller's peer |
| `GET` | `/api/usage` | session MB and live Mbps from `wg show dump` |

Example:

```bash
curl -s -X POST http://127.0.0.1:8787/api/connect \
  -H 'content-type: application/json' \
  -H 'x-device-id: 8f2c...' \
  -H 'authorization: Bearer YOUR_TOKEN' \
  -d '{"node":"sg-sin","protocol":"wireguard","dataSaver":true}'
```

The response contains a ready-to-import `wg-quick` config. The device's private
key is returned once and is **never written to disk** by the agent.

## Coordinator mode

```bash
MODE=coordinator NODES_FILE=./nodes.json AGENT_TOKEN=... node server.js
```

`nodes.json` entries then need `agent` (URL of that node's agent) and `token`.
The coordinator stores only `device → node` in memory and proxies usage calls.

## What is stored

| Data | Stored? |
| --- | --- |
| Device IP / source address | ❌ never |
| DNS queries, URLs, destinations | ❌ never |
| Traffic history | ❌ (live counters only) |
| Hashed device id + public key + tunnel IP + expiry | ✅ in `state/peers.json`, mode `600`, TTL 24 h |
| Client private keys | ❌ discarded after the connect response |

Removing `state/peers.json` only loses the bookkeeping for cleanup; peers expire
by TTL and can also be dropped with `wg set wg0 peer <pub> remove`.
