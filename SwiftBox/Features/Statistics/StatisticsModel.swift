import Foundation
import HomeboxKit
import Observation

/// Settings › Statistics: collection totals and value per location and tag.
@MainActor
@Observable
final class StatisticsModel {
    /// Bars shown per chart; the rest is summed into "Other".
    static let maxBars = 8

    private(set) var totals: GroupStatistics?
    private(set) var byLocation: [OrganizerTotal] = []
    private(set) var byTag: [OrganizerTotal] = []
    private(set) var hasLoaded = false
    var errorMessage: String?

    func load(api: any InventoryAPI) async throws {
        // The API is main-actor bound: three short requests in a row.
        let totals = try await api.statistics()
        let locations = try await api.locationTotals()
        let tags = try await api.tagTotals()
        self.totals = totals
        byLocation = Self.bars(locations)
        byTag = Self.bars(tags)
        hasLoaded = true
        errorMessage = nil
    }

    /// Positive values, largest first, the tail grouped into one "Other" bar.
    static func bars(_ totals: [OrganizerTotal], max: Int = maxBars) -> [OrganizerTotal] {
        let sorted = totals.filter { $0.total > 0 }.sorted {
            $0.total != $1.total ? $0.total > $1.total : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        var bars = sorted
        if sorted.count > max {
            let rest = sorted.dropFirst(max - 1).reduce(0) { $0 + $1.total }
            bars = Array(sorted.prefix(max - 1)) + [OrganizerTotal(id: otherID, name: String(localized: "Other"), total: rest)]
        }
        return uniquelyNamed(bars)
    }

    /// The chart groups bars by name: two "Shelf" locations get "Shelf (2)".
    private static func uniquelyNamed(_ bars: [OrganizerTotal]) -> [OrganizerTotal] {
        var seen: [String: Int] = [:]
        return bars.map { bar in
            var bar = bar
            let count = (seen[bar.name] ?? 0) + 1
            seen[bar.name] = count
            if count > 1 { bar.name = "\(bar.name) (\(count))" }
            return bar
        }
    }

    static let otherID = UUID(uuidString: "00000000-0000-0000-0000-00000000000F")!
}
