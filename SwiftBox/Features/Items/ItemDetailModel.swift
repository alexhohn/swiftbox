import Foundation
import HomeboxKit
import Observation

@MainActor
@Observable
final class ItemDetailModel {
    let id: UUID
    private(set) var entity: Entity?
    private(set) var isLoading = false
    private(set) var isSavingQuantity = false
    var errorMessage: String?

    /// Last quantity the server confirmed.
    private var savedQuantity: Double?
    /// Quantity the user asked for while a save was in flight.
    private var requestedQuantity: Double?

    init(id: UUID, entity: Entity? = nil) {
        self.id = id
        self.entity = entity
        savedQuantity = entity?.quantity
    }

    /// Photos first (primary photo first), then other attachments are ignored.
    var photos: [Attachment] {
        (entity?.attachments ?? [])
            .filter { $0.type == "photo" }
            .sorted { $0.primary && !$1.primary }
    }

    var canDecrement: Bool { (entity?.quantity ?? 0) > 0 }

    func load(api: any InventoryAPI) async throws {
        isLoading = true
        defer { isLoading = false }
        if entity == nil, let cached = (api as? CachedReads)?.cachedEntity(id: id) {
            apply(cached) // shown at once, replaced by the server's answer
        }
        let loaded = try await api.entity(id: id)
        apply(loaded)
        errorMessage = nil
    }

    func apply(_ loaded: Entity) {
        entity = loaded
        savedQuantity = loaded.quantity
        requestedQuantity = nil
    }

    /// Updates the quantity on screen at once, then saves it with PATCH.
    /// On failure the last saved quantity is shown again and the error rethrown.
    /// Taps made while a save is in flight are coalesced into one more save.
    func changeQuantity(by delta: Double, api: any InventoryAPI) async throws {
        guard var current = entity else { return }
        current.quantity = max(0, current.quantity + delta)
        entity = current
        requestedQuantity = current.quantity
        guard !isSavingQuantity else { return }

        isSavingQuantity = true
        defer { isSavingQuantity = false }
        while let target = requestedQuantity, target != savedQuantity {
            do {
                let updated = try await api.patchEntity(EntityPatch(id: id, quantity: target))
                savedQuantity = updated.quantity
                if requestedQuantity == target {
                    requestedQuantity = nil
                    entity?.quantity = updated.quantity
                }
            } catch {
                requestedQuantity = nil
                if let savedQuantity { entity?.quantity = savedQuantity }
                throw error
            }
        }
    }
}
