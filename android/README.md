# 📱 Lia VPN for Android

Real WireGuard tunnel + **4G / LTE lock** that keeps incoming calls alive.

> **මේකෙන් ලැබෙන දේ:** ඇත්තටම වැඩ කරන WireGuard VPN client එකක් (library එකේ
> userspace wireguard-go), country picker එකක්, data cap එකක්, සහ සිග්නල් අඩු
> තැන්වල 4G ලොක් කරන feature එකක් — calls එන්නේ නැති වෙන්නේ නැති විදිහට
> VoLTE guard + auto-restore එක්ක.

---

## 1. මොනවද තියෙන්නේ

| File | කරන දේ |
| --- | --- |
| `MainActivity.kt` | සම්පූර්ණ UI: connect orb, server spinner, live stats, data cap, 4G කාඩ් එක |
| `VpnManager.kt` | `GoBackend` + `Tunnel` — සැබෑ WireGuard ටනලය |
| `AgentApi.kt` | `vpn/backend/server.js` එකට කතා කරන HTTP client (health / nodes / connect / usage) |
| `LteLock.kt` | network mode lock/restore (root), system settings deep links |
| `TelephonyMonitor.kt` | network type, signal dBm, VoLTE, in-call තත්ත්වය |
| `Prefs.kt` | agent URL/token, cap, manual config, device id |

Dependencies: `com.wireguard.android:tunnel` (Apache-2.0), AndroidX, Material 3,
coroutines. වෙන පිටත service එකක් නෑ.

---

## 2. Build කරගන්න

මෙතන sandbox එකේ Android SDK/Maven access නෑ — ඒ නිසා APK එක **ඔයාගේ
machine එකේ** build කරන්න ඕන. Code සම්පූර්ණයි.

```bash
# Android Studio (Ladybug 2024.2 හෝ අලුත්) → Open → <repo>/android
# හෝ command line:
cd android
gradle wrapper            # wrapper jar එක generate කරගන්න (එක වරයි)
./gradlew assembleDebug   # app/build/outputs/apk/debug/app-debug.apk
```

අවශ්‍ය: **JDK 17**, **Android SDK 35**, Gradle 8.9 (wrapper එකේ දාලා තියෙනවා).
NDK අවශ්‍ය නෑ — WireGuard library එකේ native `.so` එක්කම AAR එකේ එනවා.

වේගයෙන් install කරන්න: `adb install -r app/build/outputs/apk/debug/app-debug.apk`

---

## 3. පළමු වරට setup

1. App එක අරින්න → උඩ දකුණේ **⚙** ඔබන්න.
2. **Agent URL**: `https://vpn.example.com` (හෝ emulator එකේ local agent නම්
   `http://10.0.2.2:8787`).
3. **Agent token**: `vpn/backend` එකේ `AGENT_TOKEN` එක.
4. **Daily cap**: උදා: `1024` (1 GB) — cap එකට ආවම auto-disconnect.
5. Save → server spinner එකේ රටවල් පේනවා → **CONNECT**.

Agent එකක් නැතුවත් වැඩ කරන්න ඕන නම්: web client එකේ **⧉ Copy config** එකෙන්
`[Interface]…` text එක ගෙන, ⚙ → *Paste a WireGuard config* එකට දාන්න. එතකොට
agent එක මඟ හැරිලා ඒ config එකෙන්ම connect වෙනවා.

---

## 4. 4G / LTE lock — ඇත්ත කතාව

### ඇයි app එකකට තනියම lock කරන්න බැරි?
Preferred network type එක වෙනස් කරන්න පුළුවන් `MODIFY_PHONE_STATE` permission එක
ඕන — ඒක **signature-level**, ඒ කියන්නේ system apps වලට විතරයි. ඒ නිසා:

| මාර්ගය | තත්ත්වය |
| --- | --- |
| **Root** (`su` → `settings put global preferred_network_mode 11` + `svc data` bounce) | app එකෙන් ස්වයංක්‍රීයව lock/restore — බොහෝ AOSP/Qualcomm device වල වැඩ කරයි, සමහර OEM වල modem එක මඟ හරියි |
| **Root නැතිව** → Network settings / Phone info (`✱#✱#4636#✱#✱`) | ඔයා තත්පරයකින් අතින් තෝරනවා — හැම device එකකම වැඩ කරන එකම විශ්වාසනීය මාර්ගය |
| **Shizuku / adb** (`adb shell settings put global preferred_network_mode 11`) | developer අයට; app එකටම run කරන්න බෑ, නමුත් command එක README එකේ |

ඒ නිසා app එකේ switch එක root නැති device එකක **disable** වෙලා, ඒ වෙනුවට
"Network settings" / "Phone info" buttons දෙනවා. බොරුවට "locked" කියලා පෙන්නන්නේ නෑ.

### Calls එන්නේ කොහොමද? (මේක තමයි වැදගත්ම කොටස)
LTE-only mode එකේ **2G/3G fallback නෑ**. ඒ නිසා calls එන්නේ **VoLTE (IMS)** සක්‍රීය
නම් විතරයි. ඒක නැති නම් call එක voicemail එකට යනවා / fail වෙනවා.

App එකේ ආරක්ෂණ 4ක් තියෙනවා:

1. **VoLTE gate** — VoLTE active නැති නම් lock කරන්නේ නෑ (හෝ රතු අවවාදයක්
   එක්ක "Lock anyway" තෝරන්න ඕන).
2. **Watchdog** — lock කරලා ඉන්නකොට හැම තත්පර 12කට radio එක බලනවා; voice
   registration නැති වුනොත් 24s කින් **auto-restore** කරලා calls බේරගන්නවා.
3. **Call-safe** — call එකක් යන/එන අතරේ mode එක වෙනස් කරන්නේ නෑ.
4. **Restore on exit** — app එකෙන් එළියට ආවම (හෝ kill කරාම) කලින් තිබුණු mode
   එකට ආපහු දානවා.

### Carrier සටහන (ශ්‍රී ලංකාව)
- **Dialog / Mobitel** — VoLTE සාමාන්‍යයෙන් ලබා දෙනවා (SIM/plan එකට අනුව).
- **Hutch / Airtel** — VoLTE ප්‍රදේශය සහ plan එක අනුව වෙනස්; lock කරන්න කලින්
  app එකේ "VoLTE active" කියලා පේනවද බලන්න.
- VoLTE on කරන්න: Settings → Mobile network → SIM → **VoLTE / Enhanced 4G LTE**.
- VoWiFi තියෙනවා නම් ඒකෙනුත් calls එනවා (Wi-Fi තියෙන තැනක).

### Lock කරලා test කරන්න ඕන විදිහ
1. Lock on කරන්න.
2. තව කෙනෙක්ට **එක call එකක්** ගන්න දෙන්න. නාද වුනා නම් ✅.
3. නාද නොවුනා නම් වහාම **Restore auto** ඔබන්න (නැත්නම් watchdog එක 24s කින්
   කරයි).
4. "4G" icon එක LTE මත රැඳී තියෙනවද බලන්න — signal අඩු තැනක speed වැඩි වෙන්න ඕන.

---

## 5. Data usage (ඔයාගේ "data වැඩිපුර යන්න බෑ" එක)

- Tunnel data usage එක **WireGuard counters වලින්ම** කියවනවා (NetworkStats එකට
  PACKAGE_USAGE_STATS අවශ්‍ය නිසා ඒක පාවිච්චි කරන්නේ නෑ).
- Session counter + daily counter + **auto-disconnect at cap**.
- Data Saver (agent එකට `dataSaver: true`) → config එකේ **MTU 1280** + in-tunnel
  DNS — mobile data වල retransmit අඩු වෙනවා (~2–5%).
- Agent එකේ IP pool එකෙන් peer එකක් විතරයි — config share කළොත් data එකට
  වෙන device එකකුත් එකතු වෙනවා, ඒ නිසා share කරන්න එපා.

---

## 6. Permissions — ඇයි ඕන

| Permission | ඇයි |
| --- | --- |
| `INTERNET` | tunnel + agent API |
| `ACCESS_NETWORK_STATE` | tunnel state |
| `READ_PHONE_STATE` | network type / signal / VoLTE status (lock එකේ ආරක්ෂාවට) |
| `POST_NOTIFICATIONS` | connect වෙලා ඉන්නකොට status notification එක |
| `FOREGROUND_SERVICE` | WireGuard VpnService |
| VPN consent dialog | පළමු connect එකේදී system එකෙන් අහනවා |

Location permission **අවශ්‍ය නෑ**. App එක traffic logs තබන්නේ නෑ.

---

## 7. Security

- Agent එක **https://** එකෙන් පමණක් public කරන්න (Caddy/Nginx). Plain `http://`
  නම් app එක අවවාද කරනවා (local address නම් හැර).
- `AGENT_TOKEN` දාන්න; app එකේ token එක SharedPreferences එකේ (app-private) තියෙනවා.
- Android වල **Always-on VPN + Block connections without VPN** දාන්න:
  Settings → Network → VPN → Lia VPN → ⚙ → *Always-on* + *Block connections*.
  ඒක තමයි OS-level kill switch එක (app එකට ඒක තනියම කරන්න බෑ).
- Config එකේ private key share කරන්න එපා; device එකකට peer එකක්.
- Battery optimisation එකෙන් app එක exempt කරන්න — නැත්නම් background එකේ
  tunnel එක kill වෙන්න පුළුවන්.

---

## 8. දැනට නැති දේවල් (අවංකව)

- **Process death** — app process එක OS එකෙන් kill කළොත් tunnel එක නවතිනවා
  (Always-on VPN දැම්මොත් system එක automatic restart කරයි).
- **Per-app split tunneling** — දැනට tunnel එකේ සියලු apps යනවා. `VpnService.Builder`
  එකේ `addDisallowedApplication()` දාලා පස්සේ කරන්න පුළුවන්.
- **Ping measurement** — node එකට ICMP යවන්නේ නෑ; agent එකේ `ping` hint එක පෙන්නනවා.
- **VoLTE detection** — API 33+ එකේ නිල API එක, ඊට පහළ voice network heuristic
  එකක්. ඒ නිසා "not detected" කියන්නේ "නැති වෙන්නත් පුළුවන්" — gate එක ඒ නිසා
  conservative.
- **4G lock reliability** — root තිබුණත් OEM modem එක අනුව වෙනස්. 100% guarantee
  එකක් දෙන්න බැරි නිසා හැම වෙලාවෙම Restore button එකයි watchdog එකයි තියෙනවා.

---

## 9. Test checklist

- [ ] Agent URL + token save → spinner එකේ රටවල් පේනවා
- [ ] Connect → system VPN dialog → "Protected" + exit IP
- [ ] Browser එකේ `whatismyip` → node එකේ IP
- [ ] Disconnect → IP ආපහු යනවා
- [ ] Daily cap 50 MB දාලා test → cap එකේදී auto-disconnect
- [ ] VoLTE active නම් 4G lock → call එකක් එනවා
- [ ] VoLTE off කරලා lock → රතු අවවාදය + watchdog restore
- [ ] Root නැති device → switch disabled + settings deep link වැඩ කරනවා
- [ ] App එකෙන් එළියට → network mode restore වෙනවා

---

## 10. Troubleshooting

| ලක්ෂණය | විසඳුම |
| --- | --- |
| `Tunnel failed: … wg-go` | ABI mismatch — debug build එකේ `ndk { abiFilters }` ඉවත් කරන්න, arm64 device එකක try කරන්න |
| Agent unreachable | URL/token, TLS cert, `curl https://…/api/health` |
| Connect වෙනවා, internet නෑ | agent එකේ forwarding/NAT (`vpn/README.md` §9), MTU 1280 try කරන්න |
| VPN dialog එක එන්නේ නෑ | වෙන VPN app එකක් active ද බලන්න (එකවර එකක් විතරයි) |
| Lock කරලා calls නෑ | VoLTE off — Restore ඔබලා Settings → SIM → VoLTE on කරන්න |
| Lock වැඩ කරන්නේ නෑ | OEM එක block කරනවා — Phone info / Network settings route එක පාවිච්චි කරන්න |
| Stats 0 පෙන්නනවා | traffic එක tunnel එක හරහා යන්නේ නෑ — config එකේ `AllowedIPs = 0.0.0.0/0` බලන්න |
