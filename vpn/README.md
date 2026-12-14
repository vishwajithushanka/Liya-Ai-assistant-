# 🛡️ Lia VPN

A fast, private, data-aware VPN: a complete client app plus a **real** WireGuard
backend. No npm packages, no build step, no telemetry.

> **මොකක්ද මේ?** — ඔයා ඉල්ලපු VPN එකේ සම්පූර්ණ client app එක (`index.html`) සහ
> ඒකට සැබෑ tunnel දෙන WireGuard server + agent එක මෙතන තියෙනවා. Browser එකට
> තනියම OS-level tunnel එකක් හදන්න බෑ — ඒ නිසා agent එකෙන් හදන `.conf` එක
> WireGuard app එකට import කරලා phone/laptop එකේ සැබෑ VPN එක ලබාගන්නවා.
> විස්තර පහළින්.

---

## 1. ඔයා ඉල්ලපු දේ → මොනවද හදලා තියෙන්නේ

| ඔයාගේ ඉල්ලීම | Implementation |
| --- | --- |
| **"පට්ට speed"** | WireGuard protocol (kernel-space, ~4× faster than OpenVPN), 25+ low-latency nodes, "Fastest server" auto-pick, live throughput graph, peak meter, MTU tuning |
| **"පිටරටින් log වෙන්න"** | Full country picker (Asia / Europe / Americas / Middle East / Oceania / Africa), exit-IP display, per-node selection, favourites, search |
| **"data වැඩිපුර යන්න බෑ"** | Live session + daily data counters, daily cap with auto-disconnect at 100% and warning at 90%, Data Saver (MTU 1280 + in-tunnel DNS caching), split tunneling to keep heavy apps off the tunnel |
| **"country එක select කරන්න පුළුවන් වෙන්න ඕන"** | Searchable server list with flags, ping, load bar, tags (🎬 streaming · ⇄ P2P · 🎮 gaming), one VPS per country = real different exit IP |
| **"privacy හොඳටම ඕන"** | Kill switch, DNS leak protection, IPv6 leak block, auto-connect on untrusted Wi-Fi, no-logs agent, privacy score, live IP leak test |

---

## 2. ගොනු

```
android/                       # 📱 Native Android app (see android/README.md)
vpn/
├── index.html                 # Client app (open this)
├── backend/
│   ├── server.js              # Zero-dependency WireGuard control API
│   ├── nodes.example.json     # Your countries / nodes
│   └── package.json
├── deploy/
│   ├── wireguard-node.sh      # Turn a fresh Ubuntu VPS into an exit node
│   └── install-agent.sh       # Install the API as a systemd service
└── README.md
```

Client කරන දේ: UI, state, data metering, leak test, agent discovery, `.conf` generation.
Agent කරන දේ: device එකකට WireGuard peer එකක් හදනවා, keypair එකක් හදනවා,
`wg` එකට peer එක add/remove කරනවා, traffic counters කියවනවා.

---

## 3. දැන් තියෙන mode දෙක

| Mode | Tunnel | භාවිතය |
| --- | --- | --- |
| **Preview mode** (default) | simulated | UI එක බලන්න, flow එක test කරන්න, demo දෙන්න |
| **Agent online** | real WireGuard | VPS එකක node + agent දාලා, mode badge එකට click කරලා URL + token දෙන්න |

Preview mode එකේ ඉඳන් "connected" කිව්වට traffic එක encrypt වෙන්නේ නෑ — ඒක
පැහැදිලිව banner එකේ සහ leak test එකේ පෙන්නනවා. සැබෑ ආරක්ෂාවට agent එක ඕන.

---

## 4. සැබෑ VPN එකක් අඤ්ඤයි කරන්න (10–15 min)

### 4.1 Node එකක් හදන්න (එක රටකට එක VPS)

Singapore / India / Germany වගේ ඕන තරම් රටවල් — එක රටකට එක VPS එකක්.
Colombo ඉඳන් අඩුම ping: **Chennai ~24ms, Mumbai ~29ms, Singapore ~38ms**.

```bash
# VPS එකට SSH කරලා
sudo apt update && sudo apt install -y git
git clone <your-repo> && cd <your-repo>/vpn/deploy
sudo WG_PORT=51820 bash wireguard-node.sh
```

Script එක අන්තිමට **server public key + endpoint** print කරනවා — ඒක
`vpn/backend/nodes.json` එකට paste කරන්න (`nodes.example.json` copy කරලා).

> Cloud security group / firewall එකේ **UDP 51820** open කරන්න අමතක කරන්න එපා.

### 4.2 Agent එක දාන්න

```bash
sudo bash install-agent.sh          # Node.js 18+ ඕන
curl -s http://127.0.0.1:8787/api/health
```

Agent එක default `127.0.0.1:8787` — ඒක public කරන්නේ නෑ. Browser එක වෙන
machine එකක ඉන්නවා නම් TLS proxy එකක් ඉස්සරහා තියන්න:

```caddyfile
vpn.example.com {
    reverse_proxy 127.0.0.1:8787
}
```

### 4.3 Client එක connect කරන්න

1. `vpn/index.html` open කරන්න.
2. උඩ දකුණේ **Preview mode** badge එකට click කරන්න.
3. Agent URL එක දෙන්න: `https://vpn.example.com` (හෝ `http://127.0.0.1:8787`).
4. Token එක දෙන්න (`/etc/lia-vpn-agent.env` එකේ `AGENT_TOKEN`).
5. රට select කරලා **Connect** ඔබන්න — දැන් stats සැබෑ `wg` counters වලින්.

### 4.4 Phone/laptop එකේ *ඇත්තටම* tunnel කරන්න

Browser එකට OS tunnel එකක් හදන්න බැරි නිසා, **⧉ Copy config** button එකෙන්
`.conf` එක ගන්න, ඒක ගැලපෙන WireGuard app එකට import කරන්න:

- Android / iOS — official **WireGuard** app
- Windows / macOS — official **WireGuard** client
- Linux — `wg-quick up lia-vpn`

එතකොට ඔයාගේ device එකේ **සියලු** traffic එක encrypt වෙලා ඒ රට හරහා යනවා.
Config එකේ private key එක එක වරයි එන්නේ — share කරන්න එපා.

### 4.5 රටවල් කිහිපයක් (coordinator)

රටවල් 3ක් ඕන නම් VPS 3ක් + එක එකේ agent. ඊට පස්සේ තව VPS එකක්
**coordinator** විදිහට:

```bash
MODE=coordinator NODES_FILE=./nodes.json AGENT_TOKEN=... node server.js
```

`nodes.json` එකේ හැම node එකකටම `agent` URL + `token` දෙන්න. Client එක
coordinator එකට කතා කරනවා, ඒක අදාළ රටේ agent එකට proxy කරනවා.

---

## 5. Data usage — ඇත්ත කතාව

VPN එකකින් **data අඩු වෙන්නේ නෑ**; ටිකක් වැඩි වෙනවා (encryption overhead).
අපි කරන්නේ ඒක අවම කරලා, ඔයාට control එක දෙන එක:

| උපක්‍රමය | ඇත්ත ප්‍රතිඵලය |
| --- | --- |
| WireGuard + MTU 1420 | OpenVPN එකට වඩා ~2–4% අඩු overhead, ගොඩක් වේගවත් |
| Data Saver (MTU 1280, DNS cache) | mobile/4G වල retransmit අඩු වෙනවා — සැබෑ ඉතිරිය ~2–5% |
| Daily cap + auto-stop | cap එකට ආවම ස්වයංක්‍රීයව නවතිනවා (90% එකේ warning) |
| Split tunneling | YouTube/Netflix/ගේම් වගේ heavy apps tunnel එකෙන් එළියට — VPN quota/battery ඉතිරි |
| Live counters | session + daily MB/GB, "Data Saver saved" estimate |

යථාර්ථවාදී අගයන්: browse පැයක් ≈ 50–150 MB · YouTube 1080p ≈ 1.5–3 GB/පැය ·
4K ≈ 7 GB/පැය. ඒ නිසා mobile data වලට cap එක 1 GB වගේ දාගෙන වැඩ කරන්න.

---

## 6. Privacy — මොනවද ඇත්තටම ලැබෙන්නේ

**Design එකෙන්ම:**
- Agent එක **access log ලියන්නේ නෑ** (IP, URL, DNS, timestamp කිසිවක් නෑ).
- Peer metadata අවම: hash කරපු device id, public key, tunnel IP, expiry. Private keys **persist වෙන්නේ නෑ**.
- Peer එකට TTL 24h — expire වුනාම auto-remove.
- IPv6 node එකේ disable කරලා leak block කරනවා.

**Client එකේ:**
- Kill switch (state + UI), DNS leak protection, IPv6 block, auto-connect on untrusted Wi-Fi, auto-reconnect.
- Leak test එකෙන් ඔයාගේ public IP එක tunnel exit එකට match වෙනවද බලනවා.
- No-logs + score — settings අනුව 0–100.

**ඇත්තටම kill switch එක OS එකේ කරන්න ඕන** (browser එකට බෑ). Linux:

```bash
# /etc/nftables.d/lia-killswitch.nft
table inet lia {
  chain output {
    type filter hook output priority 0; policy drop;
    oifname "wg0" accept
    oifname "lo" accept
    udp dport 51820 accept      # tunnel endpoint
    ct state established,related accept
  }
}
```

Windows/macOS වලට WireGuard app එකේ "Block untunneled traffic (kill-switch)" option එක on කරන්න.

**Leak test එක ගැන:** මේ client app එක browser එකේ run වෙනවා — ඒ නිසා page එක
හරහා යන traffic එක tunnel වෙන්නේ නෑ. `.conf` එක import කරලා device එක tunnel
ඇතුළේ තියෙන වෙලාවට test එක PASS වෙනවා; එතකන් එයා "EXPOSED" කියලා ඇත්ත කියනවා
(ඒක bug එකක් නෙවෙයි, නිවැරදි ප්‍රතිඵලය).

**සීමා:** VPN එකක් ඔයාගේ route එක වෙනස් කරනවා, **identity එක නෙවෙයි**.
- ISP / local Wi-Fi එකට traffic එක පෙනෙන්නේ නෑ ✅
- ඔයා login වෙන site එකට ඔයාව පේනවා ✅ (ඒකට VPN එකකින් වැඩක් නෑ)
- Bank/streaming සමහරක් datacenter IP block කරනවා — split tunnel දාන්න.
- අවංක නොවන දේවල් (KYC රවටන්න, අනුන්ගේ account, ToS කඩන region hopping) කරන්න එපා — ඒක ඔයාටම ප්‍රශ්නයක්.

---

## 7. Speed tips

1. **Nearest node** තෝරන්න — Colombo → Chennai/Singapore (24–38ms). `Fastest` chip එක.
2. **WireGuard** පාවිච්චි කරන්න; OpenVPN TCP අවසන් විකල්පයක් විතරයි (TCP-over-TCP = slow).
3. Node එකේ CPU එකයි bandwidth එකයි බලන්න — 1 vCPU එකෙන් ~600–900 Mbps WireGuard.
4. Mobile data වලට MTU **1280** (Data Saver), fiber වලට **1420**.
5. Ping අඩු නමුත් speed අඩු නම් → ඒ node එකේ load වැඩි; වෙන එකක් ගන්න.

---

## 8. Security checklist (deploy කරන කොට)

- [ ] `AGENT_TOKEN` set කරන්න (32+ random chars) — install script එකෙන් auto
- [ ] Agent එක `127.0.0.1` එකේ තියන්න, TLS proxy එකකින් පමණක් public කරන්න
- [ ] `ALLOWED_ORIGINS=https://your-client.example` (CORS lock)
- [ ] Cloud firewall: UDP 51820 + TCP 443 විතරයි
- [ ] SSH key only, fail2ban, `unattended-upgrades`
- [ ] Peer TTL 24h, `PEER_TTL_HOURS`
- [ ] Config එකේ private key share කරන්න එපා; device එකකට peer එකක්
- [ ] Node එකට snapshot/backup නෑ (no logs = no backup ඕන)

---

## 9. Troubleshooting

| ලක්ෂණය | හේතුව / විසඳුම |
| --- | --- |
| Handshake එනවා, traffic නෑ | IP forwarding / NAT / MTU. `sysctl net.ipv4.ip_forward`, `iptables -t nat -L -n -v` |
| `wg: command not found` | Node එකේ run කරන්න; test වලට `DRY_RUN=1` |
| Connect 503 | Agent එක `wg0` එකට access නෑ — `CapabilityBoundingSet=CAP_NET_ADMIN` බලන්න |
| DNS වැඩ කරන්නේ නෑ | config එකේ `DNS =` line; `dig @1.1.1.1` test |
| Streaming block | datacenter IP — split tunnel / native app / වෙන node |
| Slow | nearest node, UDP, low load; mobile නම් MTU 1280 |

---

## 10. Cost

| Provider | Plan | මිල |
| --- | --- | --- |
| Hetzner | CX22 (2 vCPU, 4 GB) | ~€4/month |
| DigitalOcean / Vultr | 1 GB droplet | $6/month |
| Oracle Cloud | Always Free ARM | $0 |

රටවල් 3ක් = ~$12–18/month. Bandwidth 20 TB ට වැඩිය — personal VPN එකකට ප්‍රමාණවත්.

---

## 11. Android app එක

`android/` ෆෝල්ඩරයේ සම්පූර්ණ Android Studio project එකක් තියෙනවා:

- **සැබෑ WireGuard tunnel** app එක ඇතුළේම (`com.wireguard.android:tunnel`, userspace
  wireguard-go). `.conf` import කරන්න ඕන නෑ — Connect එක ඔබන්න විතරයි.
- Country spinner, live down/up speed, session + daily data, **cap එකේදී auto-stop**.
- **4G / LTE lock** + **VoLTE guard**: calls එන්නේ නැති වෙන්නේ නැති විදිහට lock
  කරන්න කලින් VoLTE බලනවා, lock කරලා ඉන්නකොට watchdog එකෙන් voice registration
  බලලා අවශ්‍ය නම් auto-restore කරනවා, call එකක් අතරේ mode වෙනස් කරන්නේ නෑ.
- Root නැති device එකක lock switch එක disable වෙනවා (බොරුවට පෙන්නන්නේ නෑ) —
  ඒ වෙනුවට Network settings / Phone info (`✱#✱#4636#✱#✱`) deep links.

Setup + build + calls-related සියලු විස්තර: **`android/README.md`**.

---

## 12. iOS app එක (iPhone / iPad)

`ios/` ෆෝල්ඩරයේ සම්පූර්ණ native iOS project එකක් තියෙනවා (SwiftUI +
`NEPacketTunnelProvider` + WireGuardKit):

- **එකම agent එක, එකම node list එක, එකම data cap එක** — Android app එකේ එකම
  `POST /api/connect` flow එක. Keys අතින් type කරන්නේ නෑ.
- **4G lock iOS එකේ නෑ** — Apple public API එකක් දෙන්නේ නෑ. ඒ වෙනුවට app එක
  4G/5G තත්ත්වය පෙන්නලා Settings deep link එකක් දෙනවා (බොරුවට "locked"
  කියන්නේ නෑ).
- **Calls:** VPN එක data විතරයි අල්ලන්නේ — VoLTE calls tunnel එක හරහා යන්නේ
  නෑ, ඒ නිසා calls වලට කිසිම බලපෑමක් නෑ.

Build එකට Mac + Xcode + paid Apple Developer account ඕන (`ios/README.md`).
**Mac/Xcode නැතුවත්** iPhone එකේ දැන්ම වැඩ කරන මාර්ගය: web client එකේ
**⤓ Save .conf** → share sheet → නිල **WireGuard** app එක → Activate.

---

## 13. Next steps (ඕන නම්)

- Per-app split tunneling (Android `addDisallowedApplication`)
- QR code for the config (scan → phone)
- Multi-user accounts + quota enforcement at the agent
- Real-time ping measurement (`/api/ping` from the node) instead of static hints

මේවා ඕන එකක් කියන්න — ඊළඟට ඒක හදලා දෙන්න පුළුවන්.
