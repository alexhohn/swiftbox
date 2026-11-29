import Foundation
import HomeboxKit
import Observation

/// A location in the outline, with the number of items it holds
/// (sub-locations included).
struct LocationNode: Identifiable, Hashable {
    let id: UUID
    let name: String
    let itemCount: Int
    /// `nil` for leaves, as `OutlineGroup` expects.
    let children: [LocationNode]?

    static func tree(from index: LocationIndex) -> [LocationNode] {
        func build(_ node: LocationIndex.Node) -> LocationNode {
            let children = index.childLocations(of: node.id)
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map(build)
            return LocationNode(
                id: node.id,
                name: node.name,
                itemCount: index.itemCount(in: node.id),
                children: children.isEmpty ? nil : children
            )
        }
        return index.roots
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(build)
    }
}

/// Form state for creating a location.
@MainActor
@Observable
final class LocationEditorModel {
    var name = ""
    var parentID: UUID?
    var description = ""
    private(set) var isSaving = false
    var errorMessage: String?

    init(parentID: UUID? = nil) {
        self.parentID = parentID
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSave: Bool { !trimmedName.isEmpty && trimmedName.count <= 255 && !isSaving }

    func body(locationTypeID: UUID?) -> EntityCreate {
        EntityCreate(
            name: trimmedName,
            quantity: 1,
            description: description,
            parentId: parentID,
            entityTypeId: locationTypeID
        )
    }

    func save(api: any InventoryAPI, locationTypeID: UUID?) async throws -> Entity {
        guard let locationTypeID else { throw MissingLocationType() }
        isSaving = true
        defer { isSaving = false }
        return try await api.createEntity(body(locationTypeID: locationTypeID))
    }
}

struct MissingLocationType: LocalizedError {
    var errorDescription: String? {
        String(localized: "This server has no location type. Create one in Homebox first.")
    }
}
