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

    /// The offline cache of an account and collection:
    /// `Application Support/SwiftBoxCache/accounts/<account>[/<collection>]/`.
    /// The account from before multi-server support (`"default"`, default
    /// collection) keeps its original `SwiftBoxCache/<server>/` folder, so
    /// changes it queued offline survive the update.
    static func forAccount(_ account: SavedAccount) -> OfflineCache {
        if account.id == SavedAccount.legacyID, account.tenantID == nil {
            return OfflineCache(directory: makeFolder(serverFolderName(account.serverURL)))
        }
        var parts = ["accounts", account.id]
        if let tenant = account.tenantID { parts.append(tenant.uuidString.lowercased()) }
        return OfflineCache(directory: makeFolder(parts))
    }

    /// Deletes every cache of an account (all its collections) on logout.
    static func removeAll(for account: SavedAccount) {
        if account.id == SavedAccount.legacyID {
            try? FileManager.default.removeItem(at: folder(serverFolderName(account.serverURL)))
        }
        try? FileManager.default.removeItem(at: folder(["accounts", account.id]))
    }

    private static func serverFolderName(_ serverURL: URL) -> [String] {
        [[serverURL.host() ?? "server", serverURL.port.map(String.init)].compactMap { $0 }.joined(separator: "_")]
    }

    private static func folder(_ parts: [String]) -> URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        var folder = base.appending(path: "SwiftBoxCache", directoryHint: .isDirectory)
        for part in parts {
            folder = folder.appending(path: part.replacingOccurrences(of: "/", with: "_"), directoryHint: .isDirectory)
        }
        return folder
    }

    private static func makeFolder(_ parts: [String]) -> URL {
        var folder = folder(parts)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Not part of iCloud backups: it can always be downloaded again.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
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

    /// Keeps every cached item list in sync with a quantity changed offline,
    /// so a reload before reconnecting does not show the old value again.
    func patchCachedLists(entityID: UUID, quantity: Double) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" && file.deletingPathExtension().lastPathComponent.hasPrefix("items-") {
            let key = file.deletingPathExtension().lastPathComponent
            guard var result = load(EntityListResult.self, key: key)?.value else { continue }
            var changed = false
            for index in result.items.indices where result.items[index].id == entityID {
                result.items[index].quantity = quantity
                changed = true
            }
            if changed { save(result, key: key) }
        }
    }

    /// Removes a deleted entity from every cached list.
    func removeEntityFromCachedLists(entityID: UUID) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" && file.deletingPathExtension().lastPathComponent.hasPrefix("items-") {
            let key = file.deletingPathExtension().lastPathComponent
            guard var result = load(EntityListResult.self, key: key)?.value else { continue }
            let count = result.items.count
            result.items.removeAll { $0.id == entityID }
            guard result.items.count != count else { continue }
            result.total = result.items.count
            save(result, key: key)
        }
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
    static let treeKey = "tree", tagsKey = "tags", typesKey = "types", groupKey = "group", pendingKey = "pending-quantities", collectionsKey = "collections"
}
