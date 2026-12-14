# 🍎 Lia VPN for iPhone / iPad

Real WireGuard tunnel on iOS — same agent backend, same node list, same data cap
as the web client and the Android app.

> **මේකෙන් ලැබෙන දේ:** iPhone එකේ ඇත්තටම වැඩ කරන WireGuard VPN client එකක්
> (Apple NetworkExtension + WireGuardKit), country picker එකක්, data cap
> එකක්, සහ speed/privacy — Android app එකේ එකම agent එකට කතා කරනවා.
> Keys අතින් type කරන්න ඕන නෑ: agent එකෙන් config එක ගන්නවා.

---

## 0. ඉක්මනටම වැඩ කරන දේ (build එකක් නැතුව)

iPhone එකේ **දැන්ම** VPN එක පාවිච්චි කරන්න පුළුවන්, App Store එකේ තියෙන
නිල **WireGuard** app එක එක්ක:

1. `vpn/` web client එක open කරන්න → රටක් තෝරන්න → **Connect**.
2. **⤓ Save .conf** ඔබන්න → iOS share sheet එකේ **WireGuard** තෝරන්න
   (නැත්නම් *Save to Files* → WireGuard app එකේ *+ → Import from file*).
3. WireGuard app එකේ tunnel එක **Activate** කරන්න. ඉවරයි — calls, data,
   ඔක්කොම වැඩ කරනවා.

මේක iOS එකේ **හැම iPhone එකකම** වැඩ කරන එකම ක්‍රමයයි (App Store account,
developer program, Xcode කිසිවක් අවශ්‍ය නෑ). පහළ තියෙන native app එක ඒකම
කරන දේ, නමුත් ඔයාගේම icon/branding එකකින්, one-tap connect එකකින්.

---

## 1. මොනවද තියෙන්නේ

| File | කරන දේ |
| --- | --- |
| `LiaVPN/LiaVPNApp.swift` | `@main` SwiftUI app |
| `LiaVPN/ContentView.swift` | සම්පූර්ණ UI: connect orb, country menu, live stats, data cap, network card, ⚙ settings |
| `LiaVPN/VpnController.swift` | `NETunnelProviderManager` — save → start → stop, status + 1 s stats polling |
| `LiaVPN/AgentClient.swift` | `vpn/backend/server.js` API client (health / nodes / connect / disconnect) |
| `LiaVPN/NetworkStatus.swift` | CoreTelephony: carrier, 4G/5G status, "iOS එකේ lock කරන්න බෑ" විස්තරය |
| `LiaVPN/Prefs.swift` | agent URL/token, cap, data saver, manual config, device id, usage counter |
| `LiaVPN/Theme.swift` | web + Android එකේ එකම palette එක |
| `LiaVPNExtension/PacketTunnelProvider.swift` | `NEPacketTunnelProvider` — WireGuardKit adapter, stats channel |
| `LiaVPNExtension/WgQuickConfig.swift` | `wg-quick` → `TunnelConfiguration` parser (bundle එකට config එක යවන්නේ නෑ) |
| `Entitlements/*.entitlements` | `packet-tunnel-provider` entitlement (extension) |
| `project.yml` | XcodeGen spec — `LiaVPN` app + `LiaVPNExtension` target |

Dependencies: `WireGuardKit` (SPM, MIT) විතරයි. CocoaPods/third-party analytics නෑ.

**ගොඩක් වැදගත්:** app එකට VPN key එකක් අතින් ඉල්ලන්නේ නෑ. Agent එක
`POST /api/connect` එකෙන් සම්පූර්ණ `wg-quick` text එක එවනවා → app එක ඒක
`providerConfiguration["wgQuickConfig"]` එකේ තියලා extension එකට දෙනවා →
extension එක parse කරලා tunnel එක අදිනවා. Android එකේ flow එකමයි.

---

## 2. Build කරගන්න (Mac එකක් ඕන)

මේ sandbox එකේ Xcode/swiftc නෑ — ඒ නිසා `.ipa` එක **ඔයාගේ Mac එකේ** build
කරන්න ඕන. Code සම්පූර්ණයි.

අවශ්‍ය: **macOS 13+**, **Xcode 15+**, **XcodeGen** (`brew install xcodegen`),
**Apple Developer Program** (paid — NetworkExtension entitlement එකට අනිවාර්යයි).

```bash
cd ios
xcodegen generate          # LiaVPN.xcodeproj හැදෙනවා
open LiaVPN.xcodeproj
```

Xcode එකේ:

1. **Signing & Capabilities** → Team එක තෝරන්න (targets දෙකටම).
2. Bundle IDs වෙනස් කරන්න ඕන නම්: `lk.lia.vpn` (app) සහ `lk.lia.vpn.extension`
   — `project.yml` එකේ දෙකම එකවර වෙනස් කරලා ආපහු `xcodegen generate` කරන්න.
   Extension bundle id එක app id + `.extension` වෙන්නම ඕන (code එකේ ඒකම
   assume කරනවා).
3. **LiaVPNExtension** target එකට `WireGuardKit` package එක link වෙලා තියෙනවද බලන්න
   (project.yml එකේ තියෙනවා).
4. **WireGuard Go bridge** — `wireguard-apple` එකේ SwiftPM target එකට Go library
   එක build කරන්න බෑ, ඒ නිසා upstream README එකේ තියෙන විදිහට **එක වතාවක්**
   External Build System target එකක් හදන්න ඕන:
   - Xcode → File → New → Target → **Other → External Build System**
   - Product name: `WireGuardGoBridgeiOS`
   - Build Tool: `/usr/bin/make`
   - Arguments: `-C ${BUILD_DIR%Build/*}SourcePackages/checkouts/wireguard-apple/Sources/WireGuardKitGo`
   - Environment: `SDKROOT=iphoneos` (device), `SDKROOT=iphonesimulator` simulator build එකට
   - **LiaVPNExtension** → Build Phases → Target Dependencies → `WireGuardGoBridgeiOS` add කරන්න.
5. Scheme: `LiaVPN` → ඔයාගේ iPhone එක තෝරන්න → **Run**.
   (Physical device එකක් ඕන — simulator එකේ NetworkExtension වැඩ කරන්නේ නෑ.)

Command line build:

```bash
xcodebuild -project LiaVPN.xcodeproj -scheme LiaVPN \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/LiaVPN.xcarchive archive
```

### App Store / TestFlight
- NetworkExtension + `packet-tunnel-provider` entitlement Apple එකෙන් අනුමත වෙන්න
  ඕන (App ID එකේ Capabilities එකේ enable කරන්න — "Network Extensions").
- App Review එකට VPN apps වලට **privacy policy** එකක් අනුවර්තනයි; "no logs"
  කියනවා නම් ඒක ඇත්තටම තියෙන්න ඕන.
- TestFlight එකෙන් internal testing (90 දෙනෙක් දක්වා) — App Review එකට කලින්
  iPhone වල test කරන්න හොඳම මාර්ගය.

---

## 3. පළමු වරට setup

1. App එක අරින්න → උඩ දකුණේ **⚙** ඔබන්න.
2. **Agent URL**: `https://vpn.example.com` (හෝ Mac එකේ local agent නම්
   `http://192.168.1.x:8787`; simulator එකේ `http://127.0.0.1:8787`).
3. **Bearer token**: `vpn/backend` එකේ `AGENT_TOKEN` (auth off නම් හිස්).
4. **Daily cap**: උදා: `1024` (1 GB).
5. **Test connection** → "OK · agent online · N nodes" පේනවා නම් හරි.
6. Close → රටක් තෝරන්න (හෝ *Auto — fastest*) → **Connect** → iOS එකේ
   "Lia VPN Would Like to Add VPN Configurations" → **Allow**.

Agent එකක් නැතුව වැඩ කරන්න ඕන නම්: ⚙ → **Manual config** එකට web client
එකේ **⤓ Save .conf** එකෙන් ගත්ත text එක paste කරන්න. එතකොට agent එක මඟ
හැරිලා ඒ config එකෙන්ම connect වෙනවා (Android එකේ *Paste a WireGuard config*
එකේ එකම idea එක).

---

## 4. 4G lock — iOS එකේ ඇත්ත කතාව (වැදගත්ම කොටස)

**iOS එකේ app එකකට network mode එක (LTE-only) force කරන්න කිසිම public API
එකක් නෑ.** Apple ඒකට permission එකක් දෙන්නේ නෑ — Android එකේ
`MODIFY_PHONE_STATE` එකට සමාන දෙයක් iOS එකේ නෑ. ඒ නිසා iOS app එකේ
"4G lock" button එකක් **නෑ**, ඒක බොරුවට පෙන්නන්නෙත් නෑ.

| මාර්ගය | iOS එකේ තත්ත්වය |
| --- | --- |
| App එකෙන් LTE-only lock | ❌ කරන්න බෑ (Apple sandbox) |
| Settings → Cellular → **Voice & Data → LTE** | ✅ ඔයා තත්පර 5කින් අතින් කරන්න පුළුවන් (iOS ඒකට shortcut එකක් වුනත් දෙන්නේ නෑ) |
| Carrier field test menu `*3001#12345#*` | ⚠️ iPhone එකේ modem එකේ band/lock options — SIM/ carrier එක අනුව වෙනස්, ඇතැම් ඒවා වැඩ කරන්නේ නෑ |
| Android app එකේ 4G lock | ✅ root තියෙන Android එකේ (ඒකට `android/README.md` §4 බලන්න) |

**ඒ නිසා speed එකට iOS එකේ කරන්න පුළුවන් හොඳම දේ** app එක කරනවා:

- සිග්නල් අඩු වුනාමත් 4G තියෙන node එකක් තෝරන්න (agent එකේ `ping` hint).
- **Data Saver** (MTU 1280 + in-tunnel DNS) — retransmit අඩු වෙනවා.
- Network card එකේ ඔයා දැන් 4G/5G ද කියලා පෙන්නනවා, එක්කම අතින් lock
  කරන්න Settings deep link එකක් දෙනවා (**Open iOS Settings**).
- Wi-Fi තියෙන තැනක 4G අවශ්‍ය නෑ — tunnel එක ඕනෑම underlay එකක් මත වැඩ කරනවා
  (Wi-Fi, LTE, 5G, hotspot).

### Calls එන්නේ කොහොමද? (මේක තමයි වැදගත්ම කොටස)
iOS VPN එකක් **data traffic එක විතරයි** අල්ලන්නේ. Voice calls (VoLTE/IMS)
යන්නේ carrier එකේ voice bearer එකෙන් — VPN tunnel එක හරහා **යන්නේ නෑ**.
ඒ නිසා:

- VPN on/off කළත් **call එකක් කැඩෙන්නේ නෑ, call එකක් එන එක නවතින්නේ නෑ**.
- Android එකේ root+4G lock එකේ තිබුණු call risk එක iOS එකේ **නෑ** — මොකද iOS
  එකේ radio mode එක වෙනස් කරන්නම බෑ.
- Wi-Fi Calling on කරලා තිබ්බොත් Wi-Fi call එකක් VPN එක හරහා යනවා (ඒක data
  call එකක් නිසා) — quality එකට බලපෑමක් තියෙන්න පුළුවන් නම් Settings →
  Phone → Wi-Fi Calling off කරලා test කරන්න.
- Emergency calls (119/110/118) iOS එකේ **හැම වෙලාවෙම** carrier network එකෙන්
  යනවා, VPN එකෙන් යන්නේ නෑ.

---

## 5. Speed (ඔයාගේ "patta speed" එක)

- WireGuard — kernel එකට කිට්ටුවම perform කරන protocol එකක් (userspace wg-go,
  iOS එකේ ඒක NEPacketTunnelProvider එක ඇතුළේ).
- Node එක තෝරනකොට agent එකේ **ping** hint + **load %** පේනවා.
- MTU 1420 (default) / 1280 (Data Saver). Path MTU issues තියෙන නම් 1280 try කරන්න.
- Live stats (↓/↑ Mbps) tunnel එකේදීම තියෙනවා — speed එක බලන්න fast.com ඕන නෑ.
- **IoT/stats:** downstream counters extension එකෙන් `handleAppMessage` හරහා
  එනවා — Apple ඒකට `NEFilterDataProvider` වගේ extra entitlement එකක් ඉල්ලන්නේ නෑ.

---

## 6. Data cap (ඔයාගේ "data වැඩිපුර යන්න බෑ" එක)

- Tunnel counters වලින්ම session bytes + daily total.
- **Daily cap** එකට ආවම app එක tunnel එක **auto-disconnect** කරනවා.
- Counter එක දිනකට එක වතාවක් reset වෙනවා (`yyyy-MM-dd` day key).
- Agent එකේ IP pool එකෙන් peer එකක් විතරයි — config share කළොත් data එකට
  වෙන device එකකුත් එකතු වෙනවා, ඒ නිසා share කරන්න එපා.

---

## 7. Security

- Agent එක **https://** පමණක් public කරන්න. Plain `http://` නම් token එක
  network එකේ පේනවා.
- `AGENT_TOKEN` දාන්න; token එක app-private `UserDefaults` එකේ (iOS sandbox).
- Config එකේ private key **app එකේ memory එකේ සහ NETunnelProviderProtocol
  එකේ විතරයි** — logs වලට යන්නේ නෑ.
- **Always-on / kill switch**: iOS එකේ VPN → (i) → **Connect On Demand** on
  කරන්න. ඒකේ "Block connections without VPN" වගේ strict option එකක් iOS එකේ
  නෑ (Apple ඒක දෙන්නේ නෑ) — ඒත් on-demand එකෙන් tunnel එක auto-reconnect වෙනවා.
- App එක traffic logs තබන්නේ නෑ; කිසිම analytics SDK එකක් නෑ.

---

## 8. දැනට නැති දේවල් (අවංකව)

- **LTE lock** — iOS එකේ API එකක් නෑ (ඉහත §4). Android app එකේ ඒක තියෙනවා.
- **Kill switch (strict)** — iOS එකේ VPN app එකකට system-wide "block all without
  VPN" දෙන්නේ නෑ; Connect On Demand එකෙන් ලැබෙන එක auto-reconnect විතරයි.
- **Per-app split tunneling** — `NETunnelProvider` එකට per-app include/exclude
  API එකක් iOS එකේ නෑ (Apple ඒක දෙන්නේ නෑ). `allowedIPs` එකෙන් route-based
  split විතරයි.
- **Ping measurement** — app එක ICMP යවන්නේ නෑ; agent එකේ `ping` hint එක පෙන්නනවා.
- **Sinhala UI** — දැනට UI එක English; පස්සේ `Localizable.strings` (si) එකකින්
  Sinhala දාන්න පුළුවන් (web client එකේ තියෙන strings ඒවාම පාවිච්චි කරන්න).
- **Simulator** — NetworkExtension simulator එකේ වැඩ කරන්නේ නෑ; device එකක් ඕන.

---

## 9. Test checklist

- [ ] `xcodegen generate` → project එක open වෙනවා, errors නෑ
- [ ] Device එකේ install → VPN profile allow prompt එක එනවා
- [ ] Agent URL + token → **Test connection** = OK
- [ ] Connect → orb green → iOS status bar එකේ **VPN** icon එක
- [ ] `whatismyip` → node එකේ IP (app එකේ exit IP එකම)
- [ ] Safari fast.com → speed සාධාරණ (LTE එකේ 20–100 Mbps පරාසය)
- [ ] Call එකක් එනවා → VPN එක **කැඩෙන්නේ නෑ**, call එක clear
- [ ] Call එකක් යන අතරේ tunnel on/off → call එක නවතින්නේ නෑ
- [ ] Daily cap 50 MB → cap එකේදී auto-disconnect + අවවාදය
- [ ] Disconnect → IP ආපහු යනවා, orb grey
- [ ] App එක background → tunnel තියෙනවා; force-quit → tunnel නවතිනවා

---

## 10. Troubleshooting

| ලක්ෂණය | විසඳුම |
| --- | --- |
| `The tunnel has no WireGuard configuration` | Agent එකෙන් config එක ආවේ නෑ — URL/token බලන්න, නැත්නම් manual config දාන්න |
| `Invalid WireGuard config: …` | Paste කරපු config එකේ `PrivateKey`/`AllowedIPs` වැරදි — web client එකෙන් අලුත් එකක් ගන්න |
| `Provider is not allowed` / entitlement error | Extension එකට `packet-tunnel-provider` entitlement එක නෑ → App ID Capabilities + regenerated provisioning profile |
| Connect වෙනවා, internet නෑ | agent එකේ forwarding/NAT (`vpn/README.md` §9), MTU 1280 try කරන්න |
| Stats 0 | `AllowedIPs = 0.0.0.0/0, ::/0` බලන්න; extension එකේ log එක Xcode → Window → Devices → *Open Console* |
| `wg-go` link errors | `WireGuardGoBridgeiOS` external target එක dependency එකට දාලා නෑ (§2.4) |
| Agent unreachable (plain http) | `NSAllowsLocalNetworking` දාලා තියෙනවා; public host එකකට https පාවිච්චි කරන්න |

Extension එකේ logs: `NSLog` → Console.app (Subsystem: `LiaVPN`) හෝ
Xcode → Debug → Attach to Process → `LiaVPNExtension`.

---

## 11. Android ↔ iOS — එකම backend, වෙනස් platform

| දේ | Android (`android/`) | iOS (`ios/`) |
| --- | --- | --- |
| Tunnel | `GoBackend` (wireguard-go AAR) | `NEPacketTunnelProvider` + WireGuardKit |
| Agent API | `AgentApi.kt` | `AgentClient.swift` |
| Data cap | ✅ | ✅ |
| Country picker | ✅ | ✅ |
| **4G lock** | ✅ root තියෙන එකේ | ❌ iOS API නෑ — Settings/manual only |
| **Calls safe** | VoLTE guard + watchdog | VPN data-only නිසා calls වලට බලපෑමක් නෑ |
| Sinhala UI | ✅ | ⏳ (English දැනට) |
| Build | `./gradlew assembleDebug` | `xcodegen generate` + Xcode |
| App store | APK sideling / Play Store | TestFlight / App Store (review ඕන) |

Agent එක, node list එක, data cap එක, token එක — දෙකටම **එකම**. එකම
`vpn/backend` එකෙන් දෙන්න පුළුවන්; device දෙකට දෙන peer දෙක වෙනස්.
