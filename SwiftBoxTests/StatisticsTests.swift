import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

@MainActor
@Suite("Statistics")
struct StatisticsTests {
    @Test func loadsTotalsAndBars() async throws {
        let api = MockInventoryAPI.demo()
        let model = StatisticsModel()
        try await model.load(api: api)
        let totals = try #require(model.totals)
        #expect(totals.totalItems == api.items.count)
        #expect(totals.totalItemPrice > 0)
        #expect(!model.byLocation.isEmpty && !model.byTag.isEmpty)
        #expect(model.byLocation.map(\.total) == model.byLocation.map(\.total).sorted(by: >))
        #expect(model.hasLoaded)
    }

    @Test func barsDropZeroSortAndGroupTheTail() {
        let totals = (1...10).map { OrganizerTotal(name: "L\($0)", total: Double($0)) } + [OrganizerTotal(name: "Vide", total: 0)]
        let bars = StatisticsModel.bars(totals, max: 4)
        #expect(bars.map(\.name) == ["L10", "L9", "L8", String(localized: "Other")])
        #expect(bars.last?.total == 28) // 1 + … + 7
        #expect(bars.last?.id == StatisticsModel.otherID)
        #expect(StatisticsModel.bars([OrganizerTotal(name: "Vide", total: 0)]).isEmpty)
    }

    @Test func duplicateNamesStayApart() {
        let bars = StatisticsModel.bars([
            OrganizerTotal(name: "Étagère", total: 30),
            OrganizerTotal(name: "Étagère", total: 10),
        ])
        #expect(bars.map(\.name) == ["Étagère", "Étagère (2)"])
    }

    @Test func offlineStatisticsComeFromTheCache() async throws {
        let cache = OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "stats-\(UUID())"))
        let base = MockInventoryAPI.demo()
        let api = CachingInventoryAPI(base: base, cache: cache, connectivity: ConnectivityModel(monitorNetwork: false))
        let online = StatisticsModel()
        try await online.load(api: api)
        base.error = HomeboxError.network(code: URLError.notConnectedToInternet.rawValue, details: "offline")
        let offline = StatisticsModel()
        try await offline.load(api: api)
        #expect(offline.totals == online.totals)
        #expect(offline.byTag == online.byTag)
    }

    @Test func errorWithoutCacheIsReported() async {
        let api = MockInventoryAPI()
        api.error = HomeboxError.server(status: 500, message: nil)
        let model = StatisticsModel()
        await #expect(throws: HomeboxError.self) { try await model.load(api: api) }
        #expect(model.totals == nil)
    }
}
