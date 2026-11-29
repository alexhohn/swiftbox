import CryptoKit
import Foundation
import HomeboxKit

/// Read cache on disk (JSON files in Application Support), one folder per
/// server. Values are stored with the time they were fetched.
final class OfflineCache: @unchecked Sendable {
    let directory: URL
    private let lock = NSLock()
    private let encoder = HomeboxCoding.makeEncoder()
    private let decoder = HomeboxCoding.makeDecoder()

    private struct Envelope<Value: Codable>: Codable {
        var savedAt: Date
        var value: Value
    }

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// `Application Support/SwiftBoxCache/<server>/`.
    static func forServer(_ serverURL: URL) -> OfflineCache {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        let name = [serverURL.host() ?? "server", serverURL.port.map(String.init)].compactMap { $0 }.joined(separator: "_")
        var folder = base.appending(path: "SwiftBoxCache", directoryHint: .isDirectory)
            .appending(path: name.replacingOccurrences(of: "/", with: "_"), directoryHint: .isDirectory)
        // Not part of iCloud backups: it can always be downloaded again.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? folder.setResourceValues(values)
        return OfflineCache(directory: folder)
    }

    private func url(_ key: String) -> URL {
        directory.appending(path: key + ".json")
    }

    func save<Value: Codable>(_ value: Value, key: String, at date: Date = .now) {
        guard let data = try? encoder.encode(Envelope(savedAt: date, value: value)) else { return }
        lock.withLock { try? data.write(to: url(key), options: .atomic) }
    }

    func load<Value: Codable>(_ type: Value.Type, key: String) -> (value: Value, savedAt: Date)? {
        let data = lock.withLock { try? Data(contentsOf: url(key)) }
        guard let data, let envelope = try? decoder.decode(Envelope<Value>.self, from: data) else { return nil }
        return (envelope.value, envelope.savedAt)
    }

    func remove(key: String) {
        lock.withLock { try? FileManager.default.removeItem(at: url(key)) }
    }

    // MARK: Images

    private func imageURL(_ attachmentID: UUID) -> URL {
        directory.appending(path: "img-\(attachmentID.uuidString).bin")
    }

    func saveImage(_ data: Data, attachmentID: UUID) {
        lock.withLock { try? data.write(to: imageURL(attachmentID), options: .atomic) }
    }

    func image(attachmentID: UUID) -> Data? {
        lock.withLock { try? Data(contentsOf: imageURL(attachmentID)) }
    }

    /// Deletes everything (logout).
    func clear() {
        lock.withLock {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    // MARK: Keys

    static func key(for query: EntityQuery) -> String {
        var parts = [query.search ?? "", "\(query.page ?? 1)", "\(query.pageSize ?? 0)", query.orderBy ?? ""]
        parts += query.parentIDs.map(\.uuidString) + ["|"] + query.tagIDs.map(\.uuidString) + ["|"] + query.entityTypeIDs.map(\.uuidString)
        let digest = SHA256.hash(data: Data(parts.joined(separator: ",").utf8))
        return "items-" + digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    static func key(entity id: UUID) -> String { "entity-\(id.uuidString)" }
    static let treeKey = "tree", tagsKey = "tags", typesKey = "types", groupKey = "group", pendingKey = "pending-quantities"
}
