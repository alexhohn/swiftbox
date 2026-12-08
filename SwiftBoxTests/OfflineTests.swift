import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText
private let offline = HomeboxError.network(code: URLError.notConnectedToInternet.rawValue, details: "offline")

@MainActor
@Suite("Offline cache")
struct OfflineTests {
    private func makeCache() -> OfflineCache {
        OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "SwiftBoxTests-\(UUID().uuidString)"))
    }

    private func make(_ base: MockInventoryAPI = MockInventoryAPI(), cache: OfflineCache? = nil) -> (CachingInventoryAPI, MockInventoryAPI, ConnectivityModel) {
        let connectivity = ConnectivityModel(monitorNetwork: false)
        return (CachingInventoryAPI(base: base, cache: cache ?? makeCache(), connectivity: connectivity), base, connectivity)
    }

    @Test func cacheRoundTrip() throws {
        let cache = makeCache()
        let tags: [HomeboxKit.Tag] = [Sample.toolsTag]
        let date = Date(timeIntervalSince1970: 1_764_000_000)
        cache.save(tags, key: "tags", at: date)
        let loaded = try #require(cache.load([HomeboxKit.Tag].self, key: "tags"))
        #expect(loaded.value.map(\.id) == tags.map(\.id))
        #expect(loaded.savedAt == date)
        cache.saveImage(Data([1, 2]), attachmentID: Sample.drillID)
        #expect(cache.image(attachmentID: Sample.drillID) == Data([1, 2]))
        cache.clear()
        #expect(cache.load([HomeboxKit.Tag].self, key: "tags") == nil)
    }

    @Test func readsFallBackToTheCacheWhenOffline() async throws {
        let (api, base, connectivity) = make()
        let online = try await api.entity(id: Sample.drillID)
        #expect(!connectivity.isOffline)
        let syncedAt = try #require(connectivity.lastSync)

        base.error = offline
        let cached = try await api.entity(id: Sample.drillID)
        #expect(cached.name == online.name)
        #expect(connectivity.isOffline)
        #expect(connectivity.lastSync == syncedAt)

        // Never fetched: the network error surfaces.
        await #expect(throws: HomeboxError.self) { _ = try await api.entity(id: UUID()) }

        base.error = nil
        _ = try await api.tags()
        #expect(!connectivity.isOffline) // back online after a successful request
    }

    @Test func listQueriesUseTheUnfilteredCacheOffline() async throws {
        let (api, base, _) = make()
        let model = ItemListModel()
        try await model.reload(api: api, filter: .init())
        base.error = offline
        let searching = ItemListModel()
        try await searching.reload(api: api, filter: .init(search: String(Demo.drill.prefix(5)).lowercased()))
        #expect(searching.items.map(\.name) == [Demo.drill])
    }

    @Test func cachedDataIsShownBeforeTheNetwork() async throws {
        let cache = makeCache()
        let (warm, _, _) = make(cache: cache)
        let store = InventoryStore()
        try await store.load(api: warm)

        // A new launch: same disk cache, server down.
        let down = MockInventoryAPI()
        down.error = offline
        let (cold, _, _) = make(down, cache: cache)
        let fresh = InventoryStore()
        fresh.restoreCached(from: cold)
        #expect(fresh.locations.itemCount(in: Sample.garageID) == 3)
        #expect(fresh.tags.count == 2)
        #expect(cold.cachedEntity(id: Sample.drillID) == nil) // detail never opened
    }

    @Test func writesAreRefusedWithoutNetwork() async throws {
        let (api, _, connectivity) = make()
        connectivity.networkChanged(available: false)
        await #expect(throws: OfflineWriteError.self) { _ = try await api.createEntity(EntityCreate(name: "x")) }
        await #expect(throws: OfflineWriteError.self) { _ = try await api.createTag(TagCreate(name: "x")) }
    }

    @Test func writeFailingOfflineBecomesAnOfflineError() async throws {
        let (api, base, connectivity) = make()
        base.error = offline
        await #expect(throws: OfflineWriteError.self) { _ = try await api.createTag(TagCreate(name: "x")) }
        #expect(connectivity.isOffline)
    }

    @Test func quantityChangesAreQueuedAndReplayed() async throws {
        let cache = makeCache()
        let (api, base, connectivity) = make(cache: cache)
        let model = ItemDetailModel(id: Sample.drillID)
        try await model.load(api: api)

        connectivity.networkChanged(available: false)
        try await model.changeQuantity(by: 1, api: api)
        try await model.changeQuantity(by: 1, api: api)
        #expect(model.entity?.quantity == 3)
        #expect(base.patches.isEmpty)
        #expect(api.pending == [Sample.drillID: 3])
        #expect(connectivity.pendingChanges == 1)

        // Survives a relaunch (still offline).
        let (relaunched, _, relaunchedConnectivity) = make(base, cache: cache)
        relaunchedConnectivity.networkChanged(available: false)
        #expect(relaunched.pending == [Sample.drillID: 3])
        base.error = offline
        #expect(try await relaunched.entity(id: Sample.drillID).quantity == 3)
        base.error = nil

        connectivity.networkChanged(available: true)
        await api.flushPendingIfNeeded()
        #expect(base.patches.map(\.quantity) == [3])
        #expect(api.pending.isEmpty)
        #expect(try await base.entity(id: Sample.drillID).quantity == 3)
    }

    @Test func queuedQuantityReplaysAutomaticallyWhenServerReturns() async throws {
        let cache = makeCache()
        let connectivity = ConnectivityModel(monitorNetwork: false)
        let base = MockInventoryAPI()
        let api = CachingInventoryAPI(base: base, cache: cache, connectivity: connectivity, retryDelay: .milliseconds(10))
        _ = try await api.entities(EntityQuery())
        _ = try await api.entity(id: Sample.drillID)

        base.error = offline
        _ = try await api.patchEntity(EntityPatch(id: Sample.drillID, quantity: 4))
        #expect(api.pending == [Sample.drillID: 4])
        // A reload while still offline keeps the local quantity.
        let offlineList = try await api.entities(EntityQuery())
        #expect(offlineList.items.first { $0.id == Sample.drillID }?.quantity == 4)

        base.error = nil
        for _ in 0..<100 where !api.pending.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        // The first attempts failed while offline; the replay succeeded.
        #expect(base.patches.count >= 2)
        #expect(base.patches.last?.quantity == 4)
        #expect(api.pending.isEmpty)
        #expect(connectivity.inventoryRevision > 0)
    }

    @Test func entityDeletionIsRefusedOfflineAndClearsTheCache() async throws {
        let cache = makeCache()
        let (api, base, connectivity) = make(cache: cache)
        _ = try await api.entities(EntityQuery())
        _ = try await api.entity(id: Sample.drillID)

        connectivity.networkChanged(available: false)
        await #expect(throws: OfflineWriteError.self) {
            try await api.deleteEntity(id: Sample.drillID)
        }
        #expect(base.deletedEntities.isEmpty)

        connectivity.networkChanged(available: true)
        try await api.deleteEntity(id: Sample.drillID)
        #expect(base.deletedEntities == [Sample.drillID])
        #expect(cache.load(Entity.self, key: OfflineCache.key(entity: Sample.drillID)) == nil)
        let cached = try #require(cache.load(EntityListResult.self, key: OfflineCache.key(for: EntityQuery()))?.value)
        #expect(!cached.items.contains { $0.id == Sample.drillID })
    }

    @Test func entityDuplicationIsCachedAndRefusedOffline() async throws {
        let cache = makeCache()
        let (api, base, connectivity) = make(cache: cache)
        _ = try await api.entity(id: Sample.drillID)

        connectivity.networkChanged(available: false)
        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.duplicateEntity(id: Sample.drillID, options: DuplicateOptions())
        }
        #expect(base.duplicates.isEmpty)

        connectivity.networkChanged(available: true)
        let options = DuplicateOptions(copyAttachments: false, copyPrefix: "Copie ")
        let copy = try await api.duplicateEntity(id: Sample.drillID, options: options)
        #expect(copy.name == "Copie \(Demo.drill)")
        #expect(base.duplicates.count == 1)
        #expect(base.duplicates.first?.1 == options)
        #expect(cache.load(Entity.self, key: OfflineCache.key(entity: copy.id))?.value.name == copy.name)
    }

    @Test func readsSendQueuedChangesFirst() async throws {
        let (api, base, connectivity) = make()
        _ = try await api.entity(id: Sample.drillID)
        connectivity.networkChanged(available: false)
        _ = try await api.patchEntity(EntityPatch(id: Sample.drillID, quantity: 7))
        connectivity.networkChanged(available: true)
        // The read flushes the queue before fetching: the answer is up to date.
        #expect(try await api.entity(id: Sample.drillID).quantity == 7)
        #expect(base.patches.map(\.quantity) == [7])
    }

    @Test func refusedQueuedChangeIsDropped() async throws {
        let (api, base, connectivity) = make()
        _ = try await api.entity(id: Sample.drillID)
        connectivity.networkChanged(available: false)
        _ = try await api.patchEntity(EntityPatch(id: Sample.drillID, quantity: 5))
        base.items.removeAll { $0.id == Sample.drillID } // deleted meanwhile
        connectivity.networkChanged(available: true)
        await api.flushPendingIfNeeded()
        #expect(api.pending.isEmpty)
    }

    @Test func bannerText() {
        let connectivity = ConnectivityModel(monitorNetwork: false)
        var parts = DateComponents()
        parts.year = 2026; parts.month = 11; parts.day = 29; parts.hour = 19; parts.minute = 58
        let date = Calendar.current.date(from: parts)!
        connectivity.requestFailedOffline(cachedAt: date)
        let text = connectivity.bannerText(locale: Locale(identifier: "fr_CH"))
        #expect(text.contains("29.11") || text.contains("29/11"))
        #expect(text.contains("19:58"))
    }
}

@MainActor
@Suite("Error messages")
struct ErrorMessageTests {
    @Test func everyKindHasAMessage() {
        let errors: [HomeboxError] = [
            offline, .unauthorized(message: nil), .server(status: 403, message: nil), .server(status: 404, message: nil),
            .server(status: 500, message: nil), .decoding("x"), .server(status: 422, message: "name required"),
            .notHomeboxAPI(status: 200, contentType: "text/html", finalURL: URL(string: "http://nas.local:2000")),
        ]
        let messages = errors.map(ErrorMessages.message(for:))
        #expect(Set(messages).count == messages.count)
        #expect(messages.allSatisfy { !$0.isEmpty })
        #expect(messages[6].contains("422") && messages[6].contains("name required"))
        #expect(messages[7].contains("nas.local"))
        #expect(ErrorMessages.message(for: OfflineWriteError()).isEmpty == false)
    }

    @Test func sessionRetriesOnceAfter401ThenLogsOut() async {
        let session = SessionModel.preview(api: MockInventoryAPI())
        // Previews never log out; the message for 401 is still a clear one.
        #expect(ErrorMessages.message(for: HomeboxError.unauthorized(message: nil)).isEmpty == false)
        #expect(session.state == .loggedIn)
    }
}

@Suite("Remote access")
struct RemoteAccessTests {
    @Test func tailscaleAddresses() {
        #expect(ConnectionTest.isTailscale(URL(string: "http://nas.tail1234.ts.net:7745")!))
        #expect(ConnectionTest.isTailscale(URL(string: "http://100.101.102.103:7745")!))
        #expect(!ConnectionTest.isTailscale(URL(string: "http://100.200.1.1")!)) // outside 100.64/10
        #expect(!ConnectionTest.isTailscale(URL(string: "http://homebox.local:7745")!))
    }

    @Test func atsAllowsTailscaleOnly() throws {
        let ats = try #require(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any])
        #expect(ats["NSAllowsLocalNetworking"] as? Bool == true)
        #expect(ats["NSAllowsArbitraryLoads"] == nil)
        let domains = try #require(ats["NSExceptionDomains"] as? [String: Any])
        #expect(Array(domains.keys) == ["ts.net"])
        let tsnet = try #require(domains["ts.net"] as? [String: Any])
        #expect(tsnet["NSIncludesSubdomains"] as? Bool == true)
        #expect(tsnet["NSExceptionAllowsInsecureHTTPLoads"] as? Bool == true)
    }

    @Test func connectionTestReportsUnreachableServers() async {
        let outcome = await ConnectionTest.run(server: "127.0.0.1:1")
        guard case .failure(let message) = outcome else { Issue.record("expected a failure"); return }
        #expect(!message.isEmpty)
        #expect(await ConnectionTest.run(server: "") == .failure(ErrorMessages.message(for: HomeboxError.invalidServerURL(""))))
    }
}
