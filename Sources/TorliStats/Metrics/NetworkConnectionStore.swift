import Combine
import Foundation
import Network

struct PublicNetworkInfo: Decodable {
    struct Location: Decodable {
        let city: String?
        let state: String?
        let country: String?
        let country_code: String?

        var displayName: String? {
            var names: [String] = []
            for case let value? in [city, state, country] {
                let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty && !names.contains(name) { names.append(name) }
            }
            guard !names.isEmpty else { return nil }
            var flag = ""
            if let code = country_code?.uppercased(), code.utf8.count == 2,
               code.utf8.allSatisfy({ (65...90).contains($0) }) {
                flag = code.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined() + " "
            }
            return flag + names.joined(separator: " ")
        }
    }

    struct Provider: Decodable {
        let isp: String?
        let org: String?

        var displayName: String? {
            [isp, org].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        }
    }

    let ip: String
    let location: Location?
    let isp: Provider?

    static func decode(_ data: Data) throws -> Self {
        let info = try JSONDecoder().decode(Self.self, from: data)
        guard IPv4Address(info.ip) != nil || IPv6Address(info.ip) != nil else { throw URLError(.cannotParseResponse) }
        return info
    }

    static func query() async throws -> Self {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: URL(string: "https://api.ipquery.io/?format=json")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decode(data)
    }
}

// Keep the path observer across dashboard presentations so switching networks while
// the panel is closed also expires the in-memory lookup. It never initiates requests.
@MainActor
final class NetworkConnectionStore: ObservableObject {
    static let shared = NetworkConnectionStore()
    private let monitor = NWPathMonitor()
    @Published private(set) var connection: NetworkConnection?
    private(set) var revision = 0
    let pathChanges = PassthroughSubject<NetworkConnection, Never>()
    private var pathID: Int?
    private var cache: (info: PublicNetworkInfo, expires: Date)?

    init(observePath: Bool = true) {
        guard observePath else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let connection = NetworkConnection.read(path)
            // Route identity is in-memory only. Repeated NWPath notifications are common.
            var route = Hasher()
            route.combine(path.gateways.map(String.init(describing:)).sorted())
            route.combine(NetworkDetailsReader.primaryInterface())
            route.combine(path.supportsIPv4)
            route.combine(path.supportsIPv6)
            let pathID = route.finalize()
            Task { @MainActor in self?.update(connection, pathID: pathID) }
        }
        monitor.start(queue: DispatchQueue(label: "local.torli.stats.network-path", qos: .utility))
    }

    deinit { monitor.cancel() }

    func update(_ value: NetworkConnection, pathID: Int? = nil) {
        let changed = connection != value || self.pathID != pathID
        self.pathID = pathID
        revision += 1
        cache = nil
        connection = value
        if changed { pathChanges.send(value) }
    }

    func lookup(privacyMode: Bool, requested: Bool, now: Date = Date(),
                fetch: () async throws -> PublicNetworkInfo = PublicNetworkInfo.query) async throws -> PublicNetworkInfo? {
        guard !privacyMode, let connection, connection.kind != .offline else { return nil }
        if let cache, now < cache.expires { return cache.info }
        guard requested else { return nil }
        let current = revision
        try Task.checkCancellation()
        let info = try await fetch()
        try Task.checkCancellation()
        guard current == revision else { return nil }
        cache = (info, now.addingTimeInterval(600))
        return info
    }
}
