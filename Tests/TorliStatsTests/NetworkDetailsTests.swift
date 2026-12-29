import CoreWLAN
import XCTest
@testable import TorliStats

final class NetworkDetailsTests: XCTestCase {
    private let wifi = NetworkConnection(kind: .wifi, interface: "en0", tunnel: false)
    private let response = Data("""
        {"ip":"203.0.113.9","location":{"city":"Singapore","state":"Singapore","country":"Singapore","country_code":"sg"},
         "isp":{"isp":"","org":"Example Provider"}}
        """.utf8)

    func testBackupOnlyStoresLookupPreference() {
        let saved = SettingsBackup.snapshot(domain: ["publicNetworkLookupEnabled": true, "publicIP": "203.0.113.9"],
                                            wakaToken: nil, launchAtLogin: false)
        XCTAssertEqual(saved.preferences["publicNetworkLookupEnabled"] as? Bool, true)
        XCTAssertNil(saved.preferences["publicIP"])
    }

    func testInterfacesAndProxy() {
        let both = NetworkConnection.resolve(connected: true, primary: "en7", wifi: "en0", ethernet: "en7")
        XCTAssertEqual(both.kind, .ethernet)
        XCTAssertEqual(both.interface, "en7")
        let vpn = NetworkConnection.resolve(connected: true, primary: "utun2", wifi: "en0", ethernet: nil)
        XCTAssertEqual(vpn.kind, .wifi)
        XCTAssertEqual(vpn.interface, "en0")
        XCTAssertEqual(NetworkDetails.Proxy.resolve([:], tunnel: vpn.tunnel), .tunnel)
        XCTAssertEqual(NetworkDetails.Proxy.resolve(["ProxyAutoConfigEnable": 1], tunnel: false), .automatic)
        XCTAssertEqual(NetworkDetails.Proxy.resolve(["SOCKSEnable": 1], tunnel: false), .system)
        XCTAssertEqual(NetworkDetails.Proxy.resolve(["HTTPEnable": 0], tunnel: false), .none)
        XCTAssertEqual(NetworkDetails.Proxy.resolve(nil, tunnel: false), .unknown)
    }

    func testLinksDoNotReportMissingValuesAsMeasurements() {
        XCTAssertNil(NetworkDetails(rssi: 0).signal)
        XCTAssertNil(NetworkDetailsReader.wifiLink(mode: CWPHYMode(rawValue: 0)!, band: nil, rate: 0))
        XCTAssertEqual(NetworkDetailsReader.wifiLink(mode: .mode11ax, band: .band5GHz, rate: 907.3),
                       "Wi-Fi 6 · 5 GHz · 907 Mbps")
        XCTAssertEqual(NetworkDetailsReader.ethernetLink(media: "1000baseT"), "Ethernet · 1 Gbps")
        XCTAssertEqual(NetworkDetailsReader.ethernetLink(media: "2500Base-T"), "Ethernet · 2.5 Gbps")
        XCTAssertEqual(NetworkDetailsReader.ethernetLink(media: "10Gbase-T"), "Ethernet · 10 Gbps")
        XCTAssertNil(NetworkDetailsReader.ethernetLink(media: "autoselect"))
    }

    func testPublicInfoHandlesDuplicatesMissingAndInvalidFields() throws {
        let info = try PublicNetworkInfo.decode(response)
        XCTAssertEqual(info.location?.displayName, "🇸🇬 Singapore")
        XCTAssertEqual(info.isp?.displayName, "Example Provider")
        XCTAssertNil(try PublicNetworkInfo.decode(Data(#"{"ip":"2001:db8::1"}"#.utf8)).location)
        XCTAssertThrowsError(try PublicNetworkInfo.decode(Data(#"{"ip":"bad address"}"#.utf8)))
    }

    @MainActor
    func testLookupIsOptInPrivateCachedAndBoundToPath() async throws {
        let store = NetworkConnectionStore(observePath: false)
        let now = Date()
        var requests = 0
        func lookup(_ requested: Bool = true, privacy: Bool = false, age: Double = 0) async throws -> String? {
            try await store.lookup(privacyMode: privacy, requested: requested, now: now.addingTimeInterval(age)) {
                requests += 1
                return try PublicNetworkInfo.decode(self.response)
            }?.ip
        }
        store.update(.resolve(connected: false, primary: nil, wifi: "en0", ethernet: nil))
        _ = try await lookup()
        store.update(wifi)
        _ = try await lookup(false)
        _ = try await lookup(privacy: true)
        XCTAssertEqual(requests, 0)
        let ip = try await lookup()
        XCTAssertEqual(ip, "203.0.113.9")
        let hidden = try await lookup(privacy: true)
        XCTAssertNil(hidden)
        _ = try await lookup(age: 599)
        XCTAssertEqual(requests, 1)
        _ = try await lookup(age: 600)
        XCTAssertEqual(requests, 2)
        store.update(wifi)
        let obsolete = try await store.lookup(privacyMode: false, requested: true) {
            store.update(self.wifi)
            return try PublicNetworkInfo.decode(self.response)
        }
        XCTAssertNil(obsolete)
        let empty = try await lookup(false)
        XCTAssertNil(empty)
    }

    func testBubbleFlipsAndFitsBothColumnsAndSmallPanels() {
        for height: CGFloat in [160, 300, 820] {
            for x: CGFloat in [130, 300] {
                for y in [15, height / 2, height - 40] {
                    let anchor = CGRect(x: x, y: y, width: 42, height: 20)
                    let size = CGSize(width: 360, height: height)
                    let layout = NetworkBubblePlacement(anchor: anchor, panel: size, rows: 7)
                    XCTAssertTrue(CGRect(origin: .zero, size: size).contains(layout.frame))
                    XCTAssertFalse(layout.frame.intersects(anchor))
                    XCTAssertEqual(layout.arrowX + layout.frame.minX, anchor.midX)
                    if y == 15 { XCTAssertFalse(layout.above) }
                    if y == height - 40 { XCTAssertTrue(layout.above) }
                }
            }
        }
    }
}
