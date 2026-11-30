import Foundation
import HomeboxKit

/// Wraps the server API: successful reads are cached on disk; when the
/// server cannot be reached, reads fall back to the cache and writes are
/// refused, except quantity changes, which are queued and replayed (last
/// value wins, so replaying is safe).
@MainActor
final class CachingInventoryAPI: InventoryAPI, CachedReads {
    // Only `attachmentURL` (nonisolated, pure) reads it off the main actor.
    nonisolated(unsafe) let base: any InventoryAPI
    let cache: OfflineCache
    let connectivity: ConnectivityModel

    /// How long to wait before retrying a queued change when the server was
    /// unreachable (short in tests).
    private let retryDelay: Duration
    private var retryTask: Task<Void, Never>?

    init(base: any InventoryAPI, cache: OfflineCache, connectivity: ConnectivityModel, retryDelay: Duration = .seconds(5)) {
        self.base = base
        self.cache = cache
        self.connectivity = connectivity
        self.retryDelay = retryDelay
        pending = cache.load([UUID: Double].self, key: OfflineCache.pendingKey)?.value ?? [:]
        connectivity.pendingChanges = pending.count
    }

    // MARK: Reads

    /// Fetches, caches on success; on a network error returns the cached value.
    private func read<Value: Codable>(key: String, _ fetch: () async throws -> Value) async throws -> Value {
        // Queued changes go first, so the answer already includes them.
        if connectivity.isNetworkAvailable { await flushPendingIfNeeded() }
        do {
            let value = try await fetch()
            cache.save(value, key: key)
            connectivity.requestSucceeded()
            return value
        } catch let error as HomeboxError where error.isOffline {
            let cached = cache.load(Value.self, key: key)
            connectivity.requestFailedOffline(cachedAt: cached?.savedAt)
            guard let cached else { throw error }
            return cached.value
        }
    }

    func entities(_ query: EntityQuery) async throws -> EntityListResult {
        do {
            return try await read(key: OfflineCache.key(for: query)) { try await base.entities(query) }
        } catch let error as HomeboxError where error.isOffline {
            // Not cached for this exact query: filter the unfiltered list.
            guard let fallback = offlineFallback(for: query) else { throw error }
            return fallback
        }
    }

    func entity(id: UUID) async throws -> Entity {
        var entity = try await read(key: OfflineCache.key(entity: id)) { try await base.entity(id: id) }
        if let quantity = pending[id] { entity.quantity = quantity }
        return entity
    }

    func entities(assetID: AssetID) async throws -> EntityListResult {
        try await read(key: "asset-\(assetID.rawValue)") { try await base.entities(assetID: assetID) }
    }

    func entityTypes() async throws -> [EntityType] {
        try await read(key: OfflineCache.typesKey) { try await base.entityTypes() }
    }

    func tags() async throws -> [Tag] {
        try await read(key: OfflineCache.tagsKey) { try await base.tags() }
    }

    func tree(withItems: Bool) async throws -> [TreeItem] {
        try await read(key: OfflineCache.treeKey + (withItems ? "-items" : "")) { try await base.tree(withItems: withItems) }
    }

    func group() async throws -> HomeboxGroup {
        try await read(key: OfflineCache.groupKey) { try await base.group() }
    }

    func currencies() async throws -> [Currency] {
        try await read(key: "currencies") { try await base.currencies() }
    }

    func purchasePriceHistory(from start: Date?, to end: Date?) async throws -> ValueOverTime {
        let key = "purchase-price-\(start?.timeIntervalSince1970.description ?? "default")-\(end?.timeIntervalSince1970.description ?? "default")"
        return try await read(key: key) { try await base.purchasePriceHistory(from: start, to: end) }
    }

    func billOfMaterials() async throws -> Data {
        try await read(key: "bill-of-materials") { try await base.billOfMaterials() }
    }

    func groupMembers() async throws -> [GroupMember] {
        try await read(key: "group-members") { try await base.groupMembers() }
    }

    func groupInvitations() async throws -> [GroupInvitation] {
        try await read(key: "group-invitations") { try await base.groupInvitations() }
    }

    func itemTemplates() async throws -> [EntityTemplateSummary] {
        try await read(key: "item-templates") { try await base.itemTemplates() }
    }

    func itemTemplate(id: UUID) async throws -> EntityTemplate {
        try await read(key: "item-template-\(id.uuidString)") { try await base.itemTemplate(id: id) }
    }

    func productSearch(barcode: String) async throws -> [BarcodeProduct] {
        try await read(key: "product-\(Self.stableKey(barcode))") {
            try await base.productSearch(barcode: barcode)
        }
    }

    func qrcode(data: String) async throws -> Data {
        try await read(key: "qrcode-\(Self.stableKey(data))") { try await base.qrcode(data: data) }
    }

    func notifiers() async throws -> [Notifier] {
        try await read(key: "notifiers") { try await base.notifiers() }
    }

    func collectionExports() async throws -> [CollectionExport] {
        try await read(key: "collection-exports") { try await base.collectionExports() }
    }

    /// FNV-1a: a small, stable cache key for arbitrary query text.
    private static func stableKey(_ text: String) -> String {
        let hash = text.utf8.reduce(into: UInt64(14695981039346656037)) { hash, byte in
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        return String(hash, radix: 16)
    }

    func entityPath(id: UUID) async throws -> [EntityPath] {
        try await read(key: "entity-path-\(id.uuidString)") { try await base.entityPath(id: id) }
    }

    func customFieldNames() async throws -> [String] {
        try await read(key: "custom-field-names") { try await base.customFieldNames() }
    }

    func customFieldValues(field: String) async throws -> [String] {
        try await read(key: "custom-field-values-\(field)") { try await base.customFieldValues(field: field) }
    }

    func labelTemplates() async throws -> [LabelTemplateSummary] {
        try await read(key: "label-templates") { try await base.labelTemplates() }
    }

    func labelPresets() async throws -> [LabelPreset] {
        try await read(key: "label-presets") { try await base.labelPresets() }
    }

    func barcodeFormats() async throws -> [BarcodeFormatInfo] {
        try await read(key: "barcode-formats") { try await base.barcodeFormats() }
    }

    func previewLabelTemplate(id: UUID) async throws -> Data {
        try await read(key: "label-preview-\(id.uuidString)") { try await base.previewLabelTemplate(id: id) }
    }

    func renderLabelTemplate(id: UUID, _ request: LabelRenderRequest) async throws -> Data {
        try await write { try await base.renderLabelTemplate(id: id, request) }
    }

    func labelImage(entityID: UUID) async throws -> Data {
        try await read(key: "label-image-\(entityID.uuidString)") { try await base.labelImage(entityID: entityID) }
    }

    func labelImage(assetID: AssetID) async throws -> Data {
        try await read(key: "label-image-asset-\(assetID.rawValue)") { try await base.labelImage(assetID: assetID) }
    }

    func status() async throws -> APISummary {
        let summary = try await base.status()
        connectivity.requestSucceeded()
        return summary
    }

    func exportCSV() async throws -> Data {
        try await read(key: "export-csv") { try await base.exportCSV() }
    }

    func statistics() async throws -> GroupStatistics {
        try await read(key: "statistics") { try await base.statistics() }
    }

    func locationTotals() async throws -> [OrganizerTotal] {
        try await read(key: "statistics-locations") { try await base.locationTotals() }
    }

    func tagTotals() async throws -> [OrganizerTotal] {
        try await read(key: "statistics-tags") { try await base.tagTotals() }
    }

    func downloadAttachment(entityID: UUID, attachmentID: UUID) async throws -> (data: Data, mimeType: String?) {
        if let data = cache.image(attachmentID: attachmentID), connectivity.isOffline {
            return (data, nil)
        }
        let file = try await base.downloadAttachment(entityID: entityID, attachmentID: attachmentID)
        cache.saveImage(file.data, attachmentID: attachmentID)
        return file
    }

    nonisolated func attachmentURL(entityID: UUID, attachmentID: UUID, attachmentToken: String) -> URL {
        base.attachmentURL(entityID: entityID, attachmentID: attachmentID, attachmentToken: attachmentToken)
    }

    // MARK: Cached reads (no network)

    func cachedEntities(_ query: EntityQuery) -> EntityListResult? {
        cache.load(EntityListResult.self, key: OfflineCache.key(for: query))?.value ?? offlineFallback(for: query)
    }

    func cachedEntity(id: UUID) -> Entity? {
        cache.load(Entity.self, key: OfflineCache.key(entity: id))?.value
    }

    func cachedInventory() -> (types: [EntityType], tags: [Tag], tree: [TreeItem])? {
        guard let tree = cache.load([TreeItem].self, key: OfflineCache.treeKey + "-items") else { return nil }
        let types = cache.load([EntityType].self, key: OfflineCache.typesKey)?.value ?? []
        let tags = cache.load([Tag].self, key: OfflineCache.tagsKey)?.value ?? []
        return (types, tags, tree.value)
    }

    /// First page of the default list, filtered locally by name.
    private func offlineFallback(for query: EntityQuery) -> EntityListResult? {
        var unfiltered = EntityQuery(page: 1, pageSize: query.pageSize)
        unfiltered.entityTypeIDs = query.entityTypeIDs
        unfiltered.orderBy = query.orderBy
        guard (query.page ?? 1) == 1, var result = cache.load(EntityListResult.self, key: OfflineCache.key(for: unfiltered))?.value else {
            return nil
        }
        if let search = query.search, !search.isEmpty {
            result.items = result.items.filter {
                $0.name.localizedStandardContains(search) || $0.tags.contains { $0.name.localizedStandardContains(search) }
            }
        }
        if !query.tagIDs.isEmpty {
            result.items = result.items.filter { item in item.tags.contains { query.tagIDs.contains($0.id) } }
        }
        if !query.parentIDs.isEmpty {
            result.items = result.items.filter { $0.parent.map { query.parentIDs.contains($0.id) } ?? false }
        }
        result.total = result.items.count
        return result
    }

    // MARK: Writes

    private func write<Value>(_ operation: () async throws -> Value) async throws -> Value {
        guard connectivity.isNetworkAvailable else { throw OfflineWriteError() }
        do {
            let value = try await operation()
            connectivity.requestSucceeded()
            return value
        } catch let error as HomeboxError where error.isOffline {
            connectivity.requestFailedOffline(cachedAt: nil)
            throw OfflineWriteError()
        }
    }

    func createEntity(_ body: EntityCreate) async throws -> Entity { try await write { try await base.createEntity(body) } }
    func deleteEntity(id: UUID) async throws {
        try await write { try await base.deleteEntity(id: id) }
        pending[id] = nil
        cache.remove(key: OfflineCache.key(entity: id))
        cache.remove(key: "entity-path-\(id.uuidString)")
        cache.removeEntityFromCachedLists(entityID: id)
    }
    func duplicateEntity(id: UUID, options: DuplicateOptions) async throws -> Entity {
        let copy = try await write { try await base.duplicateEntity(id: id, options: options) }
        cache.save(copy, key: OfflineCache.key(entity: copy.id))
        return copy
    }
    func updateEntity(_ body: EntityUpdate) async throws -> Entity {
        let entity = try await write { try await base.updateEntity(body) }
        cache.save(entity, key: OfflineCache.key(entity: entity.id))
        return entity
    }
    func uploadAttachment(entityID: UUID, _ upload: AttachmentUpload) async throws -> Entity {
        try await write { try await base.uploadAttachment(entityID: entityID, upload) }
    }
    func updateAttachment(entityID: UUID, attachmentID: UUID, _ body: AttachmentUpdate) async throws -> Entity {
        try await write { try await base.updateAttachment(entityID: entityID, attachmentID: attachmentID, body) }
    }
    func deleteAttachment(entityID: UUID, attachmentID: UUID) async throws {
        try await write { try await base.deleteAttachment(entityID: entityID, attachmentID: attachmentID) }
    }
    func createTag(_ body: TagCreate) async throws -> Tag { try await write { try await base.createTag(body) } }
    func updateTag(_ body: TagUpdate) async throws -> Tag { try await write { try await base.updateTag(body) } }
    func deleteTag(id: UUID) async throws { try await write { try await base.deleteTag(id: id) } }
    func importCSV(_ data: Data, filename: String) async throws {
        try await write { try await base.importCSV(data, filename: filename) }
    }

    func updateGroup(_ body: GroupUpdate) async throws -> HomeboxGroup {
        let group = try await write { try await base.updateGroup(body) }
        cache.save(group, key: OfflineCache.groupKey)
        return group
    }

    func createGroup(_ body: GroupCreation) async throws -> HomeboxGroup {
        try await write { try await base.createGroup(body) }
    }

    func deleteGroup() async throws {
        try await write { try await base.deleteGroup() }
        cache.remove(key: OfflineCache.groupKey)
    }

    @discardableResult
    func updateProfile(_ body: UserProfileUpdate) async throws -> User {
        let user = try await write { try await base.updateProfile(body) }
        cache.save(user, key: "user")
        return user
    }

    func changePassword(_ body: PasswordChange) async throws {
        try await write { try await base.changePassword(body) }
    }

    func logoutAllSessions() async throws {
        try await write { try await base.logoutAllSessions() }
    }

    func apiKeys() async throws -> [APIKey] {
        try await read(key: "api-keys") { try await base.apiKeys() }
    }

    func createAPIKey(_ body: APIKeyCreation) async throws -> CreatedAPIKey {
        let created = try await write { try await base.createAPIKey(body) }
        cache.save(apiKeysCache + [created.metadata], key: "api-keys")
        return created
    }

    func deleteAPIKey(id: UUID) async throws {
        try await write { try await base.deleteAPIKey(id: id) }
        cache.save(apiKeysCache.filter { $0.id != id }, key: "api-keys")
    }

    private var apiKeysCache: [APIKey] {
        cache.load([APIKey].self, key: "api-keys")?.value ?? []
    }

    func createGroupInvitation(_ body: GroupInvitationCreation) async throws -> GroupInvitation {
        try await write { try await base.createGroupInvitation(body) }
    }

    func acceptGroupInvitation(token: String) async throws -> GroupInvitationAcceptance {
        try await write { try await base.acceptGroupInvitation(token: token) }
    }

    func deleteGroupInvitation(id: UUID) async throws {
        try await write { try await base.deleteGroupInvitation(id: id) }
    }

    func removeGroupMember(id: UUID) async throws {
        try await write { try await base.removeGroupMember(id: id) }
    }

    func createItem(from templateID: UUID, creation: TemplateItemCreation) async throws -> Entity {
        let entity = try await write { try await base.createItem(from: templateID, creation: creation) }
        cache.save(entity, key: OfflineCache.key(entity: entity.id))
        return entity
    }

    func createEntityType(_ body: EntityTypeCreate) async throws -> EntityType {
        let type = try await write { try await base.createEntityType(body) }
        cache.save(typesCache + [type], key: OfflineCache.typesKey)
        return type
    }

    func updateEntityType(_ body: EntityTypeUpdate) async throws -> EntityType {
        let type = try await write { try await base.updateEntityType(body) }
        cache.save(typesCache.map { $0.id == type.id ? type : $0 }, key: OfflineCache.typesKey)
        return type
    }

    func deleteEntityType(id: UUID) async throws {
        try await write { try await base.deleteEntityType(id: id) }
        cache.save(typesCache.filter { $0.id != id }, key: OfflineCache.typesKey)
    }

    private var typesCache: [EntityType] {
        cache.load([EntityType].self, key: OfflineCache.typesKey)?.value ?? []
    }

    func createNotifier(_ body: NotifierCreate) async throws -> Notifier {
        let notifier = try await write { try await base.createNotifier(body) }
        cache.save(notifiersCache + [notifier], key: "notifiers")
        return notifier
    }

    func updateNotifier(id: UUID, _ body: NotifierUpdate) async throws -> Notifier {
        let notifier = try await write { try await base.updateNotifier(id: id, body) }
        cache.save(notifiersCache.map { $0.id == notifier.id ? notifier : $0 }, key: "notifiers")
        return notifier
    }

    func deleteNotifier(id: UUID) async throws {
        try await write { try await base.deleteNotifier(id: id) }
        cache.save(notifiersCache.filter { $0.id != id }, key: "notifiers")
    }

    func testNotifier(url: String) async throws {
        try await write { try await base.testNotifier(url: url) }
    }

    private var notifiersCache: [Notifier] {
        cache.load([Notifier].self, key: "notifiers")?.value ?? []
    }

    func startCollectionExport() async throws -> CollectionExport {
        let job = try await write { try await base.startCollectionExport() }
        cache.save([job] + exportsCache, key: "collection-exports")
        return job
    }

    func collectionExport(id: UUID) async throws -> CollectionExport {
        try await read(key: "collection-export-\(id.uuidString)") { try await base.collectionExport(id: id) }
    }

    func deleteCollectionExport(id: UUID) async throws {
        try await write { try await base.deleteCollectionExport(id: id) }
        cache.save(exportsCache.filter { $0.id != id }, key: "collection-exports")
    }

    func downloadCollectionExport(id: UUID) async throws -> Data {
        try await write { try await base.downloadCollectionExport(id: id) }
    }

    func importCollectionZip(_ data: Data, filename: String) async throws -> CollectionExport {
        let job = try await write { try await base.importCollectionZip(data, filename: filename) }
        cache.save([job] + exportsCache, key: "collection-exports")
        return job
    }

    private var exportsCache: [CollectionExport] {
        cache.load([CollectionExport].self, key: "collection-exports")?.value ?? []
    }

    func maintenance(entityID: UUID, status: MaintenanceStatus) async throws -> [MaintenanceEntry] {
        try await read(key: "maintenance-\(entityID.uuidString)-\(status.rawValue)") {
            try await base.maintenance(entityID: entityID, status: status)
        }
    }
    func allMaintenance(status: MaintenanceStatus) async throws -> [MaintenanceEntry] {
        try await read(key: "maintenance-all-\(status.rawValue)") { try await base.allMaintenance(status: status) }
    }
    func createMaintenance(entityID: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry {
        try await write { try await base.createMaintenance(entityID: entityID, input) }
    }
    func updateMaintenance(id: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry {
        try await write { try await base.updateMaintenance(id: id, input) }
    }
    func deleteMaintenance(id: UUID) async throws { try await write { try await base.deleteMaintenance(id: id) } }

    // MARK: Queued quantity changes

    /// Entity ID → quantity to send. Persisted, so a relaunch keeps it.
    private(set) var pending: [UUID: Double] {
        didSet {
            cache.save(pending, key: OfflineCache.pendingKey)
            connectivity.pendingChanges = pending.count
        }
    }
    private var isFlushing = false

    func patchEntity(_ body: EntityPatch) async throws -> Entity {
        let quantityOnly = body.quantity != nil && body.parentId == nil && body.tagIds == nil
        if !connectivity.isNetworkAvailable, quantityOnly, let quantity = body.quantity {
            return queue(quantity: quantity, for: body.id)
        }
        do {
            let entity = try await write { try await base.patchEntity(body) }
            cache.save(entity, key: OfflineCache.key(entity: entity.id))
            return entity
        } catch is OfflineWriteError where quantityOnly {
            return queue(quantity: body.quantity!, for: body.id)
        }
    }

    private func queue(quantity: Double, for id: UUID) -> Entity {
        pending[id] = quantity
        cache.patchCachedLists(entityID: id, quantity: quantity)
        scheduleRetry()
        guard var entity = cachedEntity(id: id) else {
            // Should not happen: the detail screen was loaded, so it is cached.
            pending[id] = nil
            return Entity.placeholder(id: id)
        }
        entity.quantity = quantity
        cache.save(entity, key: OfflineCache.key(entity: id))
        return entity
    }

    /// A server can become unreachable while the network path stays up (VPN,
    /// Tailscale, sleeping server). Retry the queue until it is accepted, so
    /// the user does not have to pull to refresh to trigger a request.
    private func scheduleRetry() {
        guard !pending.isEmpty, retryTask == nil else { return }
        retryTask = Task { [weak self] in
            defer { self?.retryTask = nil }
            while let self, !self.pending.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: self.retryDelay)
                await self.flushPendingIfNeeded()
            }
        }
    }

    /// Sends queued quantities. Kept in the queue on network errors; dropped
    /// when the server refuses (e.g. the item was deleted meanwhile).
    func flushPendingIfNeeded() async {
        guard !pending.isEmpty, !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        var sent = 0
        for (id, quantity) in pending {
            do {
                let entity = try await base.patchEntity(EntityPatch(id: id, quantity: quantity))
                cache.save(entity, key: OfflineCache.key(entity: id))
                pending[id] = nil
                sent += 1
            } catch let error as HomeboxError where error.isOffline {
                scheduleRetry()
                return
            } catch {
                pending[id] = nil
            }
        }
        if sent > 0 {
            connectivity.requestSucceeded()
            connectivity.bumpInventoryRevision()
        }
    }
}

private extension Entity {
    /// Never shown: only to satisfy the return type when nothing is cached.
    static func placeholder(id: UUID) -> Entity {
        let json = """
        {"id":"\(id.uuidString)","name":"","description":"","quantity":0,"insured":false,"archived":false,
        "createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z","tags":[],"attachments":[],"fields":[],
        "syncChildEntityLocations":false,"serialNumber":"","modelNumber":"","manufacturer":"","lifetimeWarranty":false,
        "warrantyDetails":"","purchasePrice":0,"purchaseFrom":"","soldTo":"","soldPrice":0,"soldNotes":"","notes":""}
        """
        return try! HomeboxCoding.makeDecoder().decode(Entity.self, from: Data(json.utf8))
    }
}
