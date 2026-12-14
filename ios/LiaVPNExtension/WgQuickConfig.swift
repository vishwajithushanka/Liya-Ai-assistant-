import Foundation
import WireGuardKit

/// Minimal but strict `wg-quick` parser.
///
/// The Lia agent hands out exactly the same text the web client shows /
/// downloads (`vpn/index.html` → "Save .conf"), so the iOS app can consume it
/// without the user ever copying keys by hand.
///
/// Supported keys: `[Interface]` `PrivateKey` `Address` `DNS` `MTU` `ListenPort`,
/// `[Peer]` `PublicKey` `PresharedKey` `AllowedIPs` `Endpoint` `persistent-keepalive`.
enum WgQuickConfigError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let detail): return "Invalid WireGuard config: \(detail)"
        }
    }
}

enum WgQuickConfig {
    private static let defaultPersistentKeepAlive: UInt16 = 25

    static func parse(_ text: String, named name: String) throws -> TunnelConfiguration {
        var section: String?
        var privateKey: PrivateKey?
        var addresses: [IPAddressRange] = []
        var dns: [DNSServer] = []
        var mtu: UInt16 = 1420
        var listenPort: UInt16?

        var peers: [PeerConfiguration] = []
        var peerPublicKey: PublicKey?
        var peerPresharedKey: PreSharedKey?
        var peerAllowedIPs: [IPAddressRange] = []
        var peerEndpoint: Endpoint?
        var peerKeepAlive: UInt16? = defaultPersistentKeepAlive

        func flushPeer() throws {
            guard let publicKey = peerPublicKey else { return }
            var peer = PeerConfiguration(publicKey: publicKey)
            peer.allowedIPs = peerAllowedIPs
            peer.endpoint = peerEndpoint
            peer.persistentKeepAlive = peerKeepAlive
            peer.preSharedKey = peerPresharedKey
            peers.append(peer)

            peerPublicKey = nil
            peerPresharedKey = nil
            peerAllowedIPs = []
            peerEndpoint = nil
            peerKeepAlive = defaultPersistentKeepAlive
        }

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            if line.hasPrefix("[") && line.hasSuffix("]") {
                try flushPeer()
                let name = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces).lowercased()
                guard name == "interface" || name == "peer" else {
                    throw WgQuickConfigError.invalid("unknown section [\(name)]")
                }
                section = name
                continue
            }

            let parts = line.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else {
                throw WgQuickConfigError.invalid("expected key = value, got “\(line)”")
            }
            let key = parts[0].lowercased()
            let value = parts[1]

            switch section {
            case "interface":
                switch key {
                case "privatekey":
                    guard let parsed = PrivateKey(base64Key: value) else {
                        throw WgQuickConfigError.invalid("PrivateKey is not valid base64")
                    }
                    privateKey = parsed
                case "address":
                    try appendRanges(value, into: &addresses)
                case "dns":
                    for token in value.split(separator: ",") {
                        let server = DNSServer(from: String(token).trimmingCharacters(in: .whitespaces))
                        guard let resolved = server else {
                            throw WgQuickConfigError.invalid("bad DNS “\(token)”")
                        }
                        dns.append(resolved)
                    }
                case "mtu":
                    guard let parsed = Int(value), parsed > 0, parsed <= Int(UInt16.max) else {
                        throw WgQuickConfigError.invalid("bad MTU “\(value)”")
                    }
                    mtu = UInt16(parsed)
                case "listenport":
                    guard let parsed = Int(value), parsed > 0, parsed <= 65535 else {
                        throw WgQuickConfigError.invalid("bad ListenPort “\(value)”")
                    }
                    listenPort = UInt16(parsed)
                default:
                    // Table, PostUp, SaveConfig… are not applicable on iOS; ignore quietly.
                    break
                }

            case "peer":
                switch key {
                case "publickey":
                    guard let parsed = PublicKey(base64Key: value) else {
                        throw WgQuickConfigError.invalid("PublicKey is not valid base64")
                    }
                    peerPublicKey = parsed
                case "presharedkey":
                    guard let parsed = PreSharedKey(base64Key: value) else {
                        throw WgQuickConfigError.invalid("PresharedKey is not valid base64")
                    }
                    peerPresharedKey = parsed
                case "allowedips":
                    try appendRanges(value, into: &peerAllowedIPs)
                case "endpoint":
                    guard let parsed = Endpoint(from: value) else {
                        throw WgQuickConfigError.invalid("bad Endpoint “\(value)”")
                    }
                    peerEndpoint = parsed
                case "persistentkeepalive":
                    if value.lowercased() == "off" {
                        peerKeepAlive = nil
                    } else if let parsed = UInt16(value) {
                        peerKeepAlive = parsed
                    } else {
                        throw WgQuickConfigError.invalid("bad PersistentKeepalive “\(value)”")
                    }
                default:
                    break
                }

            default:
                throw WgQuickConfigError.invalid("key “\(key)” outside [Interface]/[Peer]")
            }
        }

        try flushPeer()

        guard let key = privateKey else {
            throw WgQuickConfigError.invalid("missing [Interface] PrivateKey")
        }
        guard !addresses.isEmpty else {
            throw WgQuickConfigError.invalid("missing [Interface] Address")
        }
        guard !peers.isEmpty else {
            throw WgQuickConfigError.invalid("missing [Peer] PublicKey")
        }

        var interface = InterfaceConfiguration(privateKey: key)
        interface.addresses = addresses
        if !dns.isEmpty { interface.dns = dns }
        interface.mtu = mtu
        interface.listenPort = listenPort

        // NOTE: TunnelConfiguration's initialiser is not throwing, but it traps on
        // duplicate peer public keys — guard here so the extension fails cleanly instead.
        let publicKeyCount = Set(peers.map { $0.publicKey }).count
        guard publicKeyCount == peers.count else {
            throw WgQuickConfigError.invalid("duplicate [Peer] PublicKey")
        }

        return TunnelConfiguration(name: name, interface: interface, peers: peers)
    }

    private static func appendRanges(_ value: String, into target: inout [IPAddressRange]) throws {
        for token in value.split(separator: ",") {
            let trimmed = String(token).trimmingCharacters(in: .whitespaces)
            guard let range = IPAddressRange(from: trimmed) else {
                throw WgQuickConfigError.invalid("bad address “\(trimmed)”")
            }
            target.append(range)
        }
    }
}
