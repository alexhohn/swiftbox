import Foundation
import HomeboxKit
import Observation

/// Paged, searchable list of items, optionally limited to some locations.
@MainActor
@Observable
final class ItemListModel {
    private(set) var items: [EntitySummary] = []
    private(set) var total = 0
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var errorMessage: String?

    let pageSize: Int
    private var page = 1
    private var filter = Filter()

    struct Filter: Equatable {
        var search = ""
        /// Locations to list items from (empty: everywhere).
        var locationIDs: [UUID] = []
        /// Non-location entity types (empty: not known yet, filtered client-side).
        var itemTypeIDs: [UUID] = []
        /// Items with any of these tags.
        var tagIDs: [UUID] = []
    }

    init(pageSize: Int = 50) {
        self.pageSize = pageSize
    }

    var canLoadMore: Bool { hasLoaded && items.count < total }

    func query(for filter: Filter, page: Int) -> EntityQuery {
        var query = EntityQuery(search: filter.search, page: page, pageSize: pageSize)
        query.parentIDs = filter.locationIDs
        query.entityTypeIDs = filter.itemTypeIDs
        query.tagIDs = filter.tagIDs
        query.orderBy = "name"
        return query
    }

    func reload(api: any InventoryAPI, filter: Filter) async throws {
        self.filter = filter
        if !hasLoaded, let cached = (api as? CachedReads)?.cachedEntities(query(for: filter, page: 1)) {
            items = cached.items.filter { !$0.isLocation } // shown at once
            total = cached.total
        }
        isLoading = true
        defer { isLoading = false }
        let result = try await api.entities(query(for: filter, page: 1))
        guard filter == self.filter else { return } // a newer request started
        page = 1
        items = result.items.filter { !$0.isLocation }
        total = result.total
        hasLoaded = true
        errorMessage = nil
    }

    func loadMore(api: any InventoryAPI) async throws {
        guard canLoadMore, !isLoading else { return }
        let filter = self.filter
        isLoading = true
        defer { isLoading = false }
        let result = try await api.entities(query(for: filter, page: page + 1))
        guard filter == self.filter else { return }
        page += 1
        let known = Set(items.map(\.id))
        items += result.items.filter { !$0.isLocation && !known.contains($0.id) }
        total = result.total
    }

    /// Reflects a change made on the detail screen without reloading.
    func replace(with entity: Entity) {
        guard let index = items.firstIndex(where: { $0.id == entity.id }) else { return }
        items[index].name = entity.name
        items[index].quantity = entity.quantity
        items[index].tags = entity.tags
    }
}
