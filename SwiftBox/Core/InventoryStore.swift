import Foundation
import HomeboxKit
import Observation

/// Data shared by every inventory screen: entity types, tags and the location
/// tree (for paths, counts and pickers). Reload after any change.
@MainActor
@Observable
final class InventoryStore {
    private(set) var entityTypes: [EntityType] = []
    private(set) var tags: [Tag] = []
    private(set) var locations: LocationIndex = .empty
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    var errorMessage: String?

    /// Bumped after every create or update so lists know to reload.
    private(set) var revision = 0

    init() {}

    /// Types of non-location entities (items, containers…).
    var itemTypeIDs: [UUID] { entityTypes.filter { !$0.isLocation }.map(\.id) }

    /// The type used when creating a location.
    var locationTypeID: UUID? {
        entityTypes.first { $0.isLocation && $0.name.caseInsensitiveCompare("Location") == .orderedSame }?.id
            ?? entityTypes.first(where: \.isLocation)?.id
    }

    var sortedTags: [Tag] {
        tags.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func load(api: any InventoryAPI) async throws {
        isLoading = true
        defer { isLoading = false }
        // Sequential: `InventoryAPI` is main-actor bound; three small LAN requests.
        let loadedTypes = try await api.entityTypes()
        let loadedTags = try await api.tags()
        let loadedTree = try await api.tree(withItems: true)
        entityTypes = loadedTypes
        self.tags = loadedTags
        locations = LocationIndex(tree: loadedTree)
        hasLoaded = true
        errorMessage = nil
    }

    /// Call after creating or editing an entity.
    func didChange(api: any InventoryAPI) async {
        revision += 1
        try? await load(api: api)
    }

    /// Lists reload; the location tree is kept (e.g. after a quantity change).
    func markItemsChanged() {
        revision += 1
    }

    /// "Garage › Workbench" for an item, from its parent.
    func path(for item: EntitySummary) -> String? {
        locations.pathString(forParent: item.parent?.id, fallbackName: item.parent?.name)
    }

    func path(for entity: Entity) -> String? {
        let parent = entity.location ?? entity.parent
        return locations.pathString(forParent: parent?.id, fallbackName: parent?.name)
    }
}
