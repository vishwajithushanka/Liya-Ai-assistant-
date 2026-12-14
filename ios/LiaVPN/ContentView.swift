import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var vpn = VpnController()
    @StateObject private var network = NetworkStatus()

    @State private var nodes: [VpnNode] = []
    @State private var selectedNode: String = Prefs.shared.nodeId
    @State private var busy = false
    @State private var errorText: String?
    @State private var exitIp: String = Prefs.shared.lastExitIP
    @State private var sessionBase: Int64 = 0
    @State private var showSettings = false
    @State private var tick = 0

    private let prefs = Prefs.shared

    private var todayBytes: Int64 {
        sessionBase + vpn.sessionBytes
    }

    private var capBytes: Int64 {
        Int64(prefs.dailyCapMb) * 1024 * 1024
    }

    private var activeNode : VpnNode? {
        nodes.first { $0.id == selectedNode }
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    header
                    connectCard
                    statsCard
                    networkCard
                    footer
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(onSaved: { Task { await loadNodes() } })
        }
        .alert("Lia VPN", isPresented: Binding(
            get: { errorText != nil },
            set: { if !$0 { errorText = nil } }
        )) {
            Button("OK", role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .task { await loadNodes() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            tick += 1
            if tick % 5 == 0 { network.refresh() }
            enforceCap()
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accent2, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 38, height: 38)
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Lia VPN").font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)
                Text("Fast · Any country · Private").font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.muted)
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .padding(9)
                    .background(Theme.card)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var connectCard: some View {
        VStack(spacing: 14) {
            orb

            Text(statusLine)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)

            // Country picker
            Menu {
                Button {
                    selectedNode = "auto"
                    prefs.nodeId = "auto"
                } label: {
                    Label("Auto — fastest node", systemImage: "bolt.fill")
                }
                if !nodes.isEmpty {
                    Divider()
                    ForEach(nodes) { node in
                        Button {
                            selectedNode = node.id
                            prefs.nodeId = node.id
                        } label: {
                            Label(node.title + (node.capacity.isEmpty ? "" : "  (\(node.capacity))"), systemImage: "globe")
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(nodeLabel)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Theme.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card2)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Theme.border.opacity(0.6), lineWidth: 1))
            }

            HStack(spacing: 10) {
                Button {
                    toggle()
                } label: {
                    Text(vpn.isConnected ? "Disconnect" : "Connect")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.bg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(vpn.isConnected ? Theme.warn : Theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy || vpn.isBusy)

                Button {
                    Task { await loadNodes() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.text)
                        .padding(.vertical, 13)
                        .padding(.horizontal, 16)
                        .background(Theme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private var orb: some View {
        Button {
            toggle()
        } label: {
            ZStack {
                Circle()
                    .fill(Theme.card2)
                    .frame(width: 168, height: 168)
                Circle()
                    .stroke(orbColor.opacity(0.20), lineWidth: 12)
                    .frame(width: 168, height: 168)
                    .blur(radius: 7)
                Circle()
                    .stroke(orbColor.opacity(0.85), lineWidth: 2)
                    .frame(width: 168, height: 168)
                VStack(spacing: 6) {
                    Image(systemName: vpn.isConnected ? "lock.shield.fill" : "shield.lefthalf.filled")
                        .font(.system(size: 40, weight: .light))
                        .foregroundColor(orbColor)
                    Text(vpn.status.label)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(1.4)
                        .foregroundColor(orbColor)
                    if busy {
                        ProgressView()
                            .tint(Theme.accent)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(busy || vpn.isBusy)
        .padding(.top, 4)
    }

    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Traffic").font(.system(size: 13, weight: .heavy)).foregroundColor(Theme.text)
                Spacer()
                Text(exitIp.isEmpty ? "exit —" : "exit \(exitIp)")
                    .mono(11)
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
            }

            HStack(spacing: 12) {
                metric(title: "DOWN", value: String(format: "%.1f", vpn.downMbps), unit: "Mbps", color: Theme.accent)
                metric(title: "UP", value: String(format: "%.1f", vpn.upMbps), unit: "Mbps", color: Theme.accent2)
                metric(title: "TODAY", value: formatBytes(todayBytes), unit: "", color: Theme.ok)
            }

            if capBytes > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.card2)
                            Capsule()
                                .fill(todayBytes >= capBytes ? Theme.danger : Theme.accent)
                                .frame(width: geo.size.width * capRatio)
                        }
                    }
                    .frame(height: 7)
                    Text("Daily cap \(prefs.dailyCapMb) MB · \(Int(capRatio * 100))% used")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.muted)
                }
            } else {
                Text("No daily cap set — unlimited data")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.muted)
            }
        }
        .card()
    }

    private var networkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mobile network").font(.system(size: 13, weight: .heavy)).foregroundColor(Theme.text)
                Spacer()
                Button {
                    network.refresh()
                } label: {
                    Text("Refresh").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.accent)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                infoChip(label: "Radio", value: network.radio,
                         color: network.isOnLte ? Theme.ok : Theme.warn)
                infoChip(label: "Carrier", value: network.carrier, color: Theme.muted)
            }

            Text(network.isOnLte
                 ? "You are already on 4G/5G — the tunnel rides on LTE, so calls and data both stay up."
                 : "iOS does not let apps force LTE-only. Use Settings → Cellular → Voice & Data, or the carrier field-test menu (*3001#12345#*) if you need to pin the radio.")
                .font(.system(size: 11))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Image(systemName: "phone.badge.checkmark")
                    .foregroundColor(Theme.ok)
                Text("Voice calls (VoLTE) never go through the VPN — the tunnel carries data only, so locking to 4G cannot cut a call.")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("Open iOS Settings")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.card2)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text("WireGuard · no logs · keys never leave the agent")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Theme.muted)
            Text("Agent: \(prefs.agentURL)")
                .mono(9)
                .foregroundColor(Theme.muted.opacity(0.8))
                .lineLimit(1)
        }
        .padding(.top, 4)
    }

    // MARK: - Pieces

    private func metric(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.0)
                .foregroundColor(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 21, weight: .heavy, design: .rounded))
                    .foregroundColor(color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(Theme.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.card2)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func infoChip(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.8)
                .foregroundColor(Theme.muted)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.card2)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Derived

    private var orbColor: Color {
        switch vpn.status {
        case .connected: return Theme.ok
        case .connecting, .reasserting: return Theme.accent
        case .disconnecting: return Theme.warn
        case .disconnected: return Theme.muted
        }
    }

    private var statusLine: String {
        switch vpn.status {
        case .connected:
            let country = activeNode?.country ?? (prefs.manualConfig.isEmpty ? "" : "Manual")
            return country.isEmpty ? "Connected · tunnel up" : "Connected · \(country)"
        case .connecting:
            return "Talking to the agent…"
        case .disconnecting:
            return "Closing the tunnel…"
        case .reasserting:
            return "Reconnecting after a network change…"
        case .disconnected:
            return prefs.manualConfig.isEmpty
                ? "Tap Connect — no typing, keys are fetched for you"
                : "Manual config mode"
        }
    }

    private var nodeLabel: String {
        if selectedNode == "auto" { return "⚡ Auto — fastest node" }
        if let node = activeNode { return node.title }
        return "🌐 Pick a country"
    }

    private var capRatio: Double {
        guard capBytes > 0 else { return 0 }
        let ratio = Double(todayBytes) / Double(capBytes)
        return Swift.min(Swift.max(ratio, 0), 1)
    }

    // MARK: - Actions

    private func toggle() {
        if vpn.isConnected || vpn.isBusy {
            vpn.disconnect()
            if let client = agentClient() {
                Task { await client.disconnect() }
            }
            return
        }
        Task { await startConnect() }
    }

    private func agentClient() -> AgentClient? {
        AgentClient(baseURL: prefs.agentURL, token: prefs.token, deviceId: prefs.deviceId)
    }

    @MainActor
    private func startConnect() async {
        busy = true
        defer { busy = false }

        do {
            let info = try await fetchConfig()
            exitIp = info.exitIp
            prefs.lastExitIP = info.exitIp
            sessionBase = prefs.todayBytes

            let host = ContentView.endpointHost(from: info.config) ?? "Lia VPN"
            try await vpn.connect(configText: info.config, serverAddress: host)
        } catch {
            errorText = error.localizedDescription
            vpn.refreshStatus()
        }
    }

    private func fetchConfig() async throws -> ConnectInfo {
        let manual = prefs.manualConfig.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manual.isEmpty {
            return ConnectInfo(config: manual, exitIp: prefs.lastExitIP, country: "Manual", city: "")
        }
        guard let client = agentClient() else {
            throw AgentError(message: "Agent URL looks wrong. Open settings and check it (e.g. http://192.168.1.50:8787).")
        }
        return try await client.connect(nodeId: selectedNode, dataSaver: prefs.dataSaver)
    }

    private func loadNodes() async {
        guard prefs.manualConfig.isEmpty, let client = agentClient() else { return }
        do {
            let list = try await client.nodes()
            nodes = list
            if !list.contains(where: { $0.id == selectedNode }) {
                selectedNode = list.first?.id ?? "auto"
            }
        } catch {
            // Offline agent: keep last known node so Connect still works in manual mode.
        }
    }

    private func enforceCap() {
        guard capBytes > 0, todayBytes >= capBytes, vpn.isConnected else { return }
        vpn.disconnect()
        errorText = "Daily data cap of \(prefs.dailyCapMb) MB reached. The tunnel was closed to protect your balance — raise the cap in settings."
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024) }
        if mb >= 1 { return String(format: "%.0f MB", mb) }
        return String(format: "%.0f KB", Double(bytes) / 1024.0)
    }

    /// Pulls the `host` out of the `Endpoint = host:port` line of a wg-quick config.
    static func endpointHost(from config: String) -> String? {
        for rawLine in config.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.lowercased().hasPrefix("endpoint") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            var host = parts[1]
            if host.hasPrefix("[") {
                if let close = host.firstIndex(of: "]") {
                    host = String(host[host.index(after: host.startIndex)..<close])
                }
            } else if let colon = host.lastIndex(of: ":") {
                host = String(host[host.startIndex..<colon])
            }
            return host.isEmpty ? nil : host
        }
        return nil
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    var onSaved: () -> Void

    @State private var agentURL = Prefs.shared.agentURL
    @State private var token = Prefs.shared.token
    @State private var capMb = Prefs.shared.dailyCapMb
    @State private var dataSaver = Prefs.shared.dataSaver
    @State private var manualConfig = Prefs.shared.manualConfig
    @State private var testResult: String?

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Agent (your VPN backend)")) {
                    TextField("http://127.0.0.1:8787", text: $agentURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField("Bearer token (optional)", text: $token)
                        .autocapitalization(.none)
                    Button {
                        Task { await testAgent() }
                    } label: {
                        Text("Test connection")
                    }
                    if let result = testResult {
                        Text(result)
                            .font(.system(size: 12))
                            .foregroundColor(result.hasPrefix("OK") ? Theme.ok : Theme.danger)
                    }
                }

                Section(header: Text("Data")) {
                    Stepper(value: $capMb, in: 0...100000, step: 500) {
                        Text(capMb == 0 ? "Daily cap: unlimited" : "Daily cap: \(capMb) MB")
                    }
                    Toggle("Data Saver (MTU 1280, DNS caching)", isOn: $dataSaver)
                }

                Section(header: Text("Manual config (optional)")) {
                    TextEditor(text: $manualConfig)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 120)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("Paste a full wg-quick config only if you cannot reach the agent. The .conf from the web client works here too.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Text("Save").bold()
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func save() {
        Prefs.shared.agentURL = agentURL
        Prefs.shared.token = token
        Prefs.shared.dailyCapMb = capMb
        Prefs.shared.dataSaver = dataSaver
        Prefs.shared.manualConfig = manualConfig.trimmingCharacters(in: .whitespacesAndNewlines)
        onSaved()
        dismiss()
    }

    private func testAgent() async {
        Prefs.shared.agentURL = agentURL
        Prefs.shared.token = token
        guard let client = AgentClient(baseURL: agentURL, token: token, deviceId: Prefs.shared.deviceId) else {
            testResult = "Bad URL"
            return
        }
        testResult = "Checking…"
        if await client.health() {
            let list = (try? await client.nodes()) ?? []
            testResult = "OK · agent online · \(list.count) nodes"
        } else {
            testResult = "Could not reach the agent"
        }
    }
}
