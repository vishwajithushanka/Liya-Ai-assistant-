import Foundation
import NetworkExtension
import WireGuardKit

/// The packet tunnel that actually carries traffic.
///
/// The host app never parses keys itself: it fetches the `wg-quick` text from the
/// Lia agent, stores it in `providerConfiguration["wgQuickConfig"]`, and this
/// extension turns it into a `TunnelConfiguration` and hands it to WireGuardKit.
final class PacketTunnelProvider: NEPacketTunnelProvider {

    enum TunnelError: LocalizedError {
        case missingConfiguration
        case startFailed(String)

        var errorDescription: String? {
            switch self {
            case .missingConfiguration:
                return "The tunnel has no WireGuard configuration. Reconnect from Lia VPN."
            case .startFailed(let detail):
                return "WireGuard backend failed to start: \(detail)"
            }
        }
    }

    private lazy var adapter = WireGuardAdapter(with: self) { level, message in
        NSLog("LiaVPN [wg %@] %@", "\(level)", message)
    }

    // MARK: - Lifecycle

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
              let text = proto.providerConfiguration?["wgQuickConfig"] as? String,
              !text.isEmpty else {
            completionHandler(TunnelError.missingConfiguration)
            return
        }

        let tunnel: TunnelConfiguration
        do {
            tunnel = try WgQuickConfig.parse(text, named: "lia0")
        } catch {
            NSLog("LiaVPN config rejected: %@", error.localizedDescription)
            completionHandler(error)
            return
        }

        adapter.start(tunnelConfiguration: tunnel) { error in
            if let error = error {
                NSLog("LiaVPN start failed: %@", "\(error)")
                completionHandler(TunnelError.startFailed("\(error)"))
            } else {
                NSLog("LiaVPN tunnel up")
                completionHandler(nil)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        adapter.stop { error in
            if let error = error {
                NSLog("LiaVPN stop failed: %@", "\(error)")
            } else {
                NSLog("LiaVPN tunnel down (reason %ld)", reason.rawValue)
            }
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
        guard let completionHandler = completionHandler else { return }

        // Message 0 = "send me the current runtime config" (rx/tx, handshake).
        // Same contract as WireGuard's own app: the host UI polls this every second.
        guard messageData.first == 0 else {
            completionHandler(nil)
            return
        }

        adapter.getRuntimeConfiguration { settings in
            completionHandler(settings?.data(using: .utf8))
        }
    }

    override func sleep(completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    override func wake() {
        // WireGuardKit re-handshakes on its own; nothing to do.
    }
}
