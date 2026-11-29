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
    /// ISO 4217 code of the collection (`GET /v1/groups`), CHF if unknown.
    private(set) var currencyCode = "CHF"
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

    /// Shows the cached types, tags and locations before the network answers.
    func restoreCached(from api: any InventoryAPI) {
        guard !hasLoaded, let cached = (api as? CachedReads)?.cachedInventory() else { return }
        entityTypes = cached.types
        tags = cached.tags
        locations = LocationIndex(tree: cached.tree)
    }

    func load(api: any InventoryAPI) async throws {
        isLoading = true
        defer { isLoading = false }
        // Sequential: `InventoryAPI` is main-actor bound; three small LAN requests.
        let loadedTypes = try await api.entityTypes()
        let loadedTags = try await api.tags()
        let loadedTree = try await api.tree(withItems: true)
        // Optional: an older server or a failure must not block the inventory.
        if let currency = try? await api.group().currency, !currency.isEmpty {
            currencyCode = currency.uppercased()
        }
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

    func tag(_ id: UUID) -> Tag? { tags.first { $0.id == id } }

    /// Creates a tag, or returns the existing one with the same name
    /// (case-insensitive), so "create on the fly" never makes duplicates.
    func createTag(name: String, color: String = "", api: any InventoryAPI) async throws -> Tag {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TagNameRequired() }
        if let existing = tags.first(where: { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return existing
        }
        let tag = try await api.createTag(TagCreate(name: name, color: color))
        tags.append(tag)
        return tag
    }

    func updateTag(_ tag: Tag, name: String, color: String, api: any InventoryAPI) async throws -> Tag {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TagNameRequired() }
        var body = TagUpdate(tag: tag)
        body.name = name
        body.color = color
        let updated = try await api.updateTag(body)
        if let index = tags.firstIndex(where: { $0.id == updated.id }) { tags[index] = updated }
        revision += 1 // item rows and chips show the new name
        return updated
    }

    func deleteTag(_ tag: Tag, api: any InventoryAPI) async throws {
        try await api.deleteTag(id: tag.id)
        tags.removeAll { $0.id == tag.id }
        revision += 1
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

struct TagNameRequired: LocalizedError {
    var errorDescription: String? { String(localized: "A tag needs a name.") }
}

/// Colors offered for tags (Homebox stores any `#RRGGBB`).
enum TagPalette {
    static let colors = ["#0F766E", "#2563EB", "#7C3AED", "#DB2777", "#DC2626", "#EA580C", "#CA8A04", "#16A34A", "#64748B"]
}

/// Items whose warranty ends within 30 days, from the CSV export (the list
/// endpoint returns no warranty dates and cannot filter on them).
@MainActor
@Observable
final class WarrantyReminderModel {
    private(set) var rows: [WarrantyRow] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var errorMessage: String?
    let days: Int

    init(days: Int = 30) {
        self.days = days
    }

    func load(api: any InventoryAPI, today: CalendarDay = .today()) async throws {
        isLoading = true
        defer { isLoading = false }
        let all = WarrantyRow.parse(csv: try await api.exportCSV())
        rows = all
            .filter { $0.status(today: today).expiresSoon(today: today, within: days) }
            .sorted { ($0.expires ?? today) < ($1.expires ?? today) }
        hasLoaded = true
        errorMessage = nil
    }

    /// Days left (0 = last day today).
    static func daysLeft(until end: CalendarDay, today: CalendarDay, calendar: Calendar = .current) -> Int {
        guard let from = calendar.date(from: today.dateComponents), let to = calendar.date(from: end.dateComponents) else { return 0 }
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }
}

enum Money {
    /// "CHF 129.90" / "129,90 $US", in the collection currency.
    static func format(_ amount: Double, currency: String, locale: Locale = .current) -> String {
        amount.formatted(.currency(code: currency).locale(locale))
    }
}
