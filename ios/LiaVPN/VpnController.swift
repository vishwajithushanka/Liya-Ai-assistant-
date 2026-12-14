import Foundation
import Combine
import NetworkExtension

/// Owns the `NETunnelProviderManager` and the live tunnel stats.
final class VpnController: ObservableObject {
    enum Status: String {
        case disconnected, connecting, connected, disconnecting, reasserting

        var label: String {
            switch self {
            case .connected: return "CONNECTED"
            case .connecting: return "CONNECTING…"
            case .disconnecting: return "DISCONNECTING…"
            case .reasserting: return "RECONNECTING…"
            case .disconnected: return "OFFLINE"
            }
        }
    }

    @Published private(set) var status: Status = .disconnected
    @Published private(set) var downMbps: Double = 0
    @Published private(set) var upMbps: Double = 0
    @Published private(set) var sessionBytes: Int64 = 0

    /// Must match the extension bundle id produced by `project.yml`
    /// (`lk.lia.vpn` app → `lk.lia.vpn.extension`).
    static var extensionBundleId: String {
        (Bundle.main.bundleIdentifier ?? "lk.lia.vpn") + ".extension"
    }

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var statsTimer: Timer?
    private var lastRx: Int64 = 0
    private var lastTx: Int64 = 0
    private var lastSample = Date()

    init() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshStatus()
        }
        Task { await loadManagerIfNeeded() }
    }

    deinit {
        if let observer = statusObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        statsTimer?.invalidate()
    }

    var isConnected: Bool { status == .connected }
    var isBusy: Bool { status == .connecting || status == .disconnecting }

    // MARK: - Tunnel lifecycle

    @MainActor
    private func loadManagerIfNeeded() async {
        if manager != nil {
            refreshStatus()
            return
        }
        let loaded: NETunnelProviderManager? = await withCheckedContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { managers, _ in
                continuation.resume(returning: managers?.first)
            }
        }
        manager = loaded
        refreshStatus()
    }

    @MainActor
    func connect(configText: String, serverAddress: String) async throws {
        status = .connecting
        await loadManagerIfNeeded()

        let manager = self.manager ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = Self.extensionBundleId
        proto.serverAddress = serverAddress
        proto.providerConfiguration = ["wgQuickConfig": configText]

        manager.protocolConfiguration = proto
        manager.localizedDescription = "Lia VPN"
        manager.isEnabled = true

        try await save(manager)
        self.manager = manager

        try manager.connection.startVPNTunnel()
        refreshStatus()
    }

    private func save(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.saveToPreferences { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        // Apple requires a reload after save, before startVPNTunnel().
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.loadFromPreferences { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func disconnect() {
        guard let connection = manager?.connection else {
            status = .disconnected
            return
        }
        status = .disconnecting
        connection.stopVPNTunnel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.refreshStatus()
        }
    }

    func refreshStatus() {
        guard let connection = manager?.connection else {
            status = .disconnected
            return
        }
        switch connection.status {
        case .connected:
            status = .connected
            startStats()
        case .connecting:
            status = .connecting
        case .reasserting:
            status = .reasserting
        case .disconnecting:
            status = .disconnecting
        case .invalid, .disconnected:
            status = .disconnected
            stopStats()
        @unknown default:
            status = .disconnected
            stopStats()
        }
    }

    // MARK: - Live stats (through the extension, no extra entitlement needed)

    private func startStats() {
        guard statsTimer == nil else { return }
        lastRx = 0
        lastTx = 0
        lastSample = Date()
        sessionBytes = 0
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.pollStats()
        }
        RunLoop.main.add(timer, forMode: .common)
        statsTimer = timer
        pollStats()
    }

    private func stopStats() {
        statsTimer?.invalidate()
        statsTimer = nil
        downMbps = 0
        upMbps = 0
        sessionBytes = 0
    }

    private func pollStats() {
        guard let session = manager?.connection as? NETunnelProviderSession else { return }
        // `Data([0])` is the "give me runtime config" message understood by
        // LiaVPNExtension/PacketTunnelProvider.swift.
        do {
            try session.sendProviderMessage(Data([0])) { [weak self] response in
                guard let self = self,
                      let data = response,
                      let text = String(data: data, encoding: .utf8) else { return }
                self.applyRuntimeConfig(text)
            }
        } catch {
            // The extension is not up yet; the next tick retries.
        }
    }

    /// Parses the `wg show`-style dump produced by `WireGuardAdapter.getRuntimeConfiguration`.
    private func applyRuntimeConfig(_ text: String) {
        var rx: Int64 = 0
        var tx: Int64 = 0
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            guard parts.count >= 8 else { continue }
            if let peerRx = Int64(parts[5]) { rx = max(rx, peerRx) }
            if let peerTx = Int64(parts[6]) { tx = max(tx, peerTx) }
        }

        let now = Date()
        let elapsed = now.timeIntervalSince(lastSample)
        if elapsed > 0.2 {
            let dRx = max(0, rx - lastRx)
            let dTx = max(0, tx - lastTx)
            downMbps = Double(dRx) * 8.0 / elapsed / 1_000_000.0
            upMbps = Double(dTx) * 8.0 / elapsed / 1_000_000.0
            if rx + tx > 0 {
                sessionBytes = rx + tx
                Prefs.shared.addUsage(dRx + dTx)
            }
            lastRx = rx
            lastTx = tx
            lastSample = now
        }
    }
}
