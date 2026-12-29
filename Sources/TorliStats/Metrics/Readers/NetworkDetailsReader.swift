import CFNetwork
import CoreWLAN
import Foundation
import Network
import SystemConfiguration

struct NetworkConnection: Equatable {
    enum Kind: String {
        case wifi, ethernet, offline, other

        var title: String { StatsL10n.text("network.\(rawValue)") }
    }

    let kind: Kind
    let interface: String?
    let tunnel: Bool

    static func resolve(connected: Bool, primary: String?, wifi: String?, ethernet: String?) -> Self {
        guard connected else { return Self(kind: .offline, interface: nil, tunnel: false) }
        let tunnel = primary.map { name in ["utun", "ppp", "ipsec"].contains { name.hasPrefix($0) } } ?? false
        if let ethernet, ethernet == primary || wifi == nil {
            return Self(kind: .ethernet, interface: ethernet, tunnel: tunnel)
        }
        if let wifi {
            return Self(kind: .wifi, interface: wifi, tunnel: tunnel)
        }
        return Self(kind: .other, interface: primary, tunnel: tunnel)
    }

    static func read(_ path: NWPath) -> Self {
        let primary = NetworkDetailsReader.primaryInterface()
        func active(_ type: NWInterface.InterfaceType) -> String? {
            guard path.usesInterfaceType(type) else { return nil }
            let names = path.availableInterfaces.filter { $0.type == type }.map(\.name)
            return names.first(where: { $0 == primary }) ?? names.first
        }
        return resolve(connected: path.status == .satisfied, primary: primary,
                       wifi: active(.wifi), ethernet: active(.wiredEthernet))
    }
}

struct NetworkDetails {
    enum Proxy: String {
        case automatic, system, tunnel, none, unknown

        var title: String { StatsL10n.text("network.proxy.\(rawValue)") }

        static func resolve(_ settings: [String: Any]?, tunnel: Bool) -> Self {
            guard let settings else { return tunnel ? .tunnel : .unknown }
            func enabled(_ key: String) -> Bool { (settings[key] as? NSNumber)?.boolValue == true }
            if enabled("ProxyAutoConfigEnable") || enabled("ProxyAutoDiscoveryEnable") { return .automatic }
            if enabled("HTTPEnable") || enabled("HTTPSEnable") || enabled("SOCKSEnable") { return .system }
            return tunnel ? .tunnel : .none
        }
    }

    var ipv4: String?
    var proxy: Proxy = .unknown
    var rssi: Int?
    var link: String?

    var signal: String? {
        guard let rssi, rssi < 0 else { return nil }
        let key = rssi >= -60 ? "strong" : rssi >= -75 ? "fair" : "weak"
        return "\(StatsL10n.text("network.\(key)")) · \(rssi) dBm"
    }
}

enum NetworkDetailsReader {
    private static func state(_ key: String) -> [String: Any]? {
        SCDynamicStoreCopyValue(nil, key as CFString) as? [String: Any]
    }

    static func primaryInterface() -> String? {
        for family in ["IPv4", "IPv6"] {
            if let name = state("State:/Network/Global/\(family)")?["PrimaryInterface"] as? String { return name }
        }
        return nil
    }

    // Only called from the detail bubble, off the main thread. No Wi-Fi scan or SSID lookup.
    static func read(_ connection: NetworkConnection, hideAddress: Bool) async -> NetworkDetails {
        guard let name = connection.interface else { return NetworkDetails() }
        let proxies = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any]
        var details = NetworkDetails(proxy: .resolve(proxies, tunnel: connection.tunnel))
        if !hideAddress {
            let addresses = state("State:/Network/Interface/\(name)/IPv4")?["Addresses"] as? [String]
            details.ipv4 = addresses?.first
        }
        switch connection.kind {
        case .wifi:
            if let wifi = CWWiFiClient.shared().interface(withName: name) {
                details.rssi = wifi.rssiValue()
                details.link = wifiLink(mode: wifi.activePHYMode(), band: wifi.wlanChannel()?.channelBand,
                                        rate: wifi.transmitRate())
            }
        case .ethernet:
            details.link = ethernetLink(media: activeMedia(name))
        default: break
        }
        return details
    }

    static func wifiLink(mode: CWPHYMode, band: CWChannelBand?, rate: Double) -> String? {
        var parts: [String] = []
        switch mode {
        case .mode11n: parts.append("Wi-Fi 4")
        case .mode11ac: parts.append("Wi-Fi 5")
        case .mode11ax: parts.append("Wi-Fi 6")
        case .mode11a: parts.append("802.11a")
        case .mode11b: parts.append("802.11b")
        case .mode11g: parts.append("802.11g")
        // The 11be case is absent in older SDKs supported by the release workflow.
        default: if mode.rawValue == 7 { parts.append("Wi-Fi 7") }
        }
        switch band {
        case .band2GHz: parts.append("2.4 GHz")
        case .band5GHz: parts.append("5 GHz")
        case .band6GHz: parts.append("6 GHz")
        default: break
        }
        if rate.isFinite, rate > 0 { parts.append(String(format: "%.0f Mbps", rate)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func activeMedia(_ name: String) -> String? {
        let interfaces = SCNetworkInterfaceCopyAll() as! [SCNetworkInterface]
        guard let interface = interfaces.first(where: { SCNetworkInterfaceGetBSDName($0) as String? == name }) else { return nil }
        var active: Unmanaged<CFDictionary>?
        guard SCNetworkInterfaceCopyMediaOptions(interface, nil, &active, nil, false),
              let media = active?.takeRetainedValue() as? [String: Any] else { return nil }
        return media[kSCPropNetEthernetMediaSubType as String] as? String
    }

    static func ethernetLink(media: String?) -> String? {
        guard let media, let base = media.range(of: "base", options: .caseInsensitive) else { return nil }
        let prefix = media[..<base.lowerBound].lowercased()
        if prefix.hasSuffix("g"), let speed = Double(prefix.dropLast()), speed > 0 {
            return "Ethernet · \(prefix.dropLast()) Gbps"
        }
        guard let mbps = Int(prefix), mbps > 0 else { return nil }
        if mbps < 1000 { return "Ethernet · \(mbps) Mbps" }
        return String(format: "Ethernet · %g Gbps", Double(mbps) / 1000)
    }
}
