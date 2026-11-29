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
    func uploadAttachment(entityID: UUID, _ upload: AttachmentUpload) async throws -> Entity
    func status() async throws -> APISummary
    nonisolated func attachmentURL(entityID: UUID, attachmentID: UUID, attachmentToken: String) -> URL
}

extension APIClient: InventoryAPI {}
