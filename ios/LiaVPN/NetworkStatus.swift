import Foundation
import Combine
import CoreTelephony

/// Read-only radio/carrier info plus the honest iOS story about 4G locking.
final class NetworkStatus: ObservableObject {
    @Published private(set) var radio: String = "…"
    @Published private(set) var carrier: String = ""

    private let info = CTTelephonyNetworkInfo()

    init() {
        refresh()
    }

    func refresh() {
        let providers = info.serviceSubscriberCellularProviders
        if let name = providers?.values.compactMap({ $0.carrierName }).first, !name.isEmpty {
            carrier = name
        } else {
            carrier = "—"
        }

        let technologies = info.serviceCurrentRadioAccessTechnology
        if let tech = technologies?.values.compactMap({ NetworkStatus.name(for: $0) }).first {
            radio = tech
        } else {
            radio = "No cellular data"
        }
    }

    /// `true` when the phone is on LTE/5G right now – i.e. the tunnel is already
    /// carrying traffic over 4G and there is nothing to lock.
    var isOnLte: Bool {
        radio.hasPrefix("4G") || radio.hasPrefix("5G")
    }

    static func name(for technology: String) -> String? {
        switch technology {
        case CTRadioAccessTechnologyLTE:
            return "4G LTE"
        case CTRadioAccessTechnologyNR, CTRadioAccessTechnologyNRNSA:
            return "5G"
        case CTRadioAccessTechnologyWCDMA,
             CTRadioAccessTechnologyHSDPA,
             CTRadioAccessTechnologyHSUPA,
             CTRadioAccessTechnologyeHRPD,
             CTRadioAccessTechnologyCDMAEVDORev0,
             CTRadioAccessTechnologyCDMAEVDORevA,
             CTRadioAccessTechnologyCDMAEVDORevB:
            return "3G"
        case CTRadioAccessTechnologyGPRS, CTRadioAccessTechnologyEdge:
            return "2G"
        default:
            return nil
        }
    }
}
