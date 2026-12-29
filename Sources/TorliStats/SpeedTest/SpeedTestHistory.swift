import Foundation

/// One atomic document per run. Details live alongside 'record', so deleting a
/// run removes its details and adding a run never re-encodes another version's fields.
struct SpeedTestHistory {
    struct Entry: Codable {
        let version: Int
        let record: SpeedTestRecord
    }

    let directory: URL
    private let files = FileManager.default

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("TorliStats/SpeedTests", isDirectory: true)) {
        self.directory = directory
    }

    func url(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }

    func load() throws -> (records: [SpeedTestRecord], damaged: Bool) {
        var records = [SpeedTestRecord]()
        var damaged = false
        for file in try documents() {
            guard let data = try? Data(contentsOf: file),
                  let entry = try? JSONDecoder().decode(Entry.self, from: data),
                  entry.version == 1, entry.record.id.uuidString == file.deletingPathExtension().lastPathComponent else {
                damaged = true
                continue
            }
            records.append(entry.record)
        }
        return (records.sorted { $0.date > $1.date }, damaged)
    }

    private func documents() throws -> [URL] {
        guard files.fileExists(atPath: directory.path) else { return [] }
        return try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey],
                                              options: [.skipsHiddenFiles]).filter {
            $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil &&
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    func save(_ record: SpeedTestRecord, existing: [SpeedTestRecord]) throws {
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        let data = try encoder.encode(Entry(version: 1, record: record))
        try data.write(to: url(record.id), options: .atomic)

        // Only age out plain records we own. Foreign modes and augmented entries
        // do not count toward this quota, even if their base measurements are readable.
        guard existing.count >= 100 else { return }
        let keys = try object(data)
        var count = 1
        for item in existing where item.mode == "quick" && item.id != record.id {
            let stored = try object(Data(contentsOf: url(item.id)))
            guard stored.keys.allSatisfy(keys.keys.contains),
                  let fields = stored["record"] as? [String: Any],
                  let known = try JSONSerialization.jsonObject(with: encoder.encode(item)) as? [String: Any],
                  fields.keys.allSatisfy(known.keys.contains), (1...SpeedRating.currentRule).contains(item.rule) else { continue }
            count += 1
            if count > 100 { try delete(item.id) }
        }
    }

    private func object(_ data: Data) throws -> [String: Any] {
        guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return result
    }

    func delete(_ id: UUID) throws { try files.removeItem(at: url(id)) }
    func clear() throws {
        for file in try documents() { try files.removeItem(at: file) }
    }
}
