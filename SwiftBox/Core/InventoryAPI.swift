import Foundation
import HomeboxKit

/// The part of the Homebox API the inventory screens use. `APIClient`
/// conforms; previews and tests use `MockInventoryAPI`.
@MainActor
protocol InventoryAPI: AnyObject {
    func entities(_ query: EntityQuery) async throws -> EntityListResult
    func entity(id: UUID) async throws -> Entity
    func entities(assetID: AssetID) async throws -> EntityListResult
    func entityTypes() async throws -> [EntityType]
    func tags() async throws -> [Tag]
    func tree(withItems: Bool) async throws -> [TreeItem]
    func createEntity(_ body: EntityCreate) async throws -> Entity
    func updateEntity(_ body: EntityUpdate) async throws -> Entity
    func patchEntity(_ body: EntityPatch) async throws -> Entity
    func deleteEntity(id: UUID) async throws
    func duplicateEntity(id: UUID, options: DuplicateOptions) async throws -> Entity
    func entityPath(id: UUID) async throws -> [EntityPath]
    func customFieldNames() async throws -> [String]
    func customFieldValues(field: String) async throws -> [String]
    func uploadAttachment(entityID: UUID, _ upload: AttachmentUpload) async throws -> Entity
    func updateAttachment(entityID: UUID, attachmentID: UUID, _ body: AttachmentUpdate) async throws -> Entity
    func deleteAttachment(entityID: UUID, attachmentID: UUID) async throws
    func downloadAttachment(entityID: UUID, attachmentID: UUID) async throws -> (data: Data, mimeType: String?)
    func status() async throws -> APISummary
    func group() async throws -> HomeboxGroup
    func currencies() async throws -> [Currency]
    func updateGroup(_ body: GroupUpdate) async throws -> HomeboxGroup
    func createGroup(_ body: GroupCreation) async throws -> HomeboxGroup
    func deleteGroup() async throws
    func updateProfile(_ body: UserProfileUpdate) async throws -> User
    func changePassword(_ body: PasswordChange) async throws
    func logoutAllSessions() async throws
    func apiKeys() async throws -> [APIKey]
    func createAPIKey(_ body: APIKeyCreation) async throws -> CreatedAPIKey
    func deleteAPIKey(id: UUID) async throws
    func groupMembers() async throws -> [GroupMember]
    func groupInvitations() async throws -> [GroupInvitation]
    func createGroupInvitation(_ body: GroupInvitationCreation) async throws -> GroupInvitation
    func acceptGroupInvitation(token: String) async throws -> GroupInvitationAcceptance
    func deleteGroupInvitation(id: UUID) async throws
    func removeGroupMember(id: UUID) async throws
    func itemTemplates() async throws -> [EntityTemplateSummary]
    func itemTemplate(id: UUID) async throws -> EntityTemplate
    func createItem(from templateID: UUID, creation: TemplateItemCreation) async throws -> Entity
    func productSearch(barcode: String) async throws -> [BarcodeProduct]
    func qrcode(data: String) async throws -> Data
    func createEntityType(_ body: EntityTypeCreate) async throws -> EntityType
    func updateEntityType(_ body: EntityTypeUpdate) async throws -> EntityType
    func deleteEntityType(id: UUID) async throws
    func notifiers() async throws -> [Notifier]
    func createNotifier(_ body: NotifierCreate) async throws -> Notifier
    func updateNotifier(id: UUID, _ body: NotifierUpdate) async throws -> Notifier
    func deleteNotifier(id: UUID) async throws
    func testNotifier(url: String) async throws
    func collectionExports() async throws -> [CollectionExport]
    func startCollectionExport() async throws -> CollectionExport
    func collectionExport(id: UUID) async throws -> CollectionExport
    func deleteCollectionExport(id: UUID) async throws
    func downloadCollectionExport(id: UUID) async throws -> Data
    func importCollectionZip(_ data: Data, filename: String) async throws -> CollectionExport
    func exportCSV() async throws -> Data
    func importCSV(_ data: Data, filename: String) async throws
    func statistics() async throws -> GroupStatistics
    func locationTotals() async throws -> [OrganizerTotal]
    func tagTotals() async throws -> [OrganizerTotal]
    func purchasePriceHistory(from start: Date?, to end: Date?) async throws -> ValueOverTime
    func billOfMaterials() async throws -> Data
    func createTag(_ body: TagCreate) async throws -> Tag
    func updateTag(_ body: TagUpdate) async throws -> Tag
    func deleteTag(id: UUID) async throws
    func maintenance(entityID: UUID, status: MaintenanceStatus) async throws -> [MaintenanceEntry]
    func allMaintenance(status: MaintenanceStatus) async throws -> [MaintenanceEntry]
    func createMaintenance(entityID: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry
    func updateMaintenance(id: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry
    func deleteMaintenance(id: UUID) async throws
    func labelTemplates() async throws -> [LabelTemplateSummary]
    func labelPresets() async throws -> [LabelPreset]
    func barcodeFormats() async throws -> [BarcodeFormatInfo]
    func previewLabelTemplate(id: UUID) async throws -> Data
    func renderLabelTemplate(id: UUID, _ request: LabelRenderRequest) async throws -> Data
    func labelImage(entityID: UUID) async throws -> Data
    func labelImage(assetID: AssetID) async throws -> Data
    nonisolated func attachmentURL(entityID: UUID, attachmentID: UUID, attachmentToken: String) -> URL
}

extension APIClient: InventoryAPI {}

/// Cached reads, for showing data before (or without) the network.
/// Only `CachingInventoryAPI` has a cache; everything else returns `nil`.
@MainActor
protocol CachedReads {
    func cachedEntities(_ query: EntityQuery) -> EntityListResult?
    func cachedEntity(id: UUID) -> Entity?
    func cachedInventory() -> (types: [EntityType], tags: [Tag], tree: [TreeItem])?
}
