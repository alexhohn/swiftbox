import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

/// Two fake Homebox servers, `a.test` (two collections) and `b.test` (one).
final class FakeHomebox: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var requests: [URLRequest] = []
    /// Answer 401 to every request to these hosts (expired session).
    nonisolated(unsafe) static var refused: Set<String> = []
    /// Fail every request to these hosts as if offline.
    nonisolated(unsafe) static var offline: Set<String> = []

    static let home = UUID(uuidString: "af0ee328-5c08-401d-a94b-b10f65384638")!
    static let workshop = UUID(uuidString: "bc62163e-6101-4163-bb70-d2f9ce55af3b")!
    static let other = UUID(uuidString: "e40ce38b-b038-419f-a4d4-4cab9f9d3091")!

    static func reset() {
        lock.withLock {
            requests = []
            refused = []
            offline = []
        }
    }

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeHomebox.self]
        return URLSession(configuration: configuration)
    }

    static func makeAuth(store: [String: InMemoryTokenStore] = [:]) -> (String) -> AuthService {
        let stores = StoreBox(store)
        return { id in AuthService(store: stores.store(for: id), urlSession: FakeHomebox.session) }
    }

    final class StoreBox: @unchecked Sendable {
        private var stores: [String: InMemoryTokenStore]
        private let lock = NSLock()
        init(_ stores: [String: InMemoryTokenStore]) { self.stores = stores }
        func store(for id: String) -> InMemoryTokenStore {
            lock.withLock {
                if let store = stores[id] { return store }
                let store = InMemoryTokenStore()
                stores[id] = store
                return store
            }
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let host = request.url?.host() ?? ""
        let path = request.url?.path() ?? ""
        let (refused, offline) = Self.lock.withLock {
            Self.requests.append(request)
            return (Self.refused.contains(host), Self.offline.contains(host))
        }
        if offline {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        var status = 200
        var body: String
        let isA = host == "a.test"
        switch path {
        case "/api/v1/status":
            body = #"{"health":true,"versions":null,"title":"Homebox","message":"Track, Manage, and Organize your Things","build":{"version":"nightly","commit":"HEAD","buildTime":"now"},"latest":{"version":"v0.27.1","date":"2026-10-23 18:27:49 +0000 UTC"},"demo":false,"allowRegistration":true,"labelPrinting":false,"oidc":{"buttonText":"Sign in with OIDC","enabled":false,"allowLocal":true},"telemetry":{"enabled":false}}"#
        case "/api/v1/users/login":
            body = #"{"token":"Bearer TOKEN-\#(host)","expiresAt":"2099-01-01T00:00:00Z","attachmentToken":"ATT"}"#
        case "/api/v1/users/self":
            let name = isA ? "Marie" : "Paul"
            let groups = isA ? "\"\(Self.home)\",\"\(Self.workshop)\"" : "\"\(Self.other)\""
            body = #"{"item":{"id":"\#(UUID())","name":"\#(name)","email":"\#(name.lowercased())@\#(host)","isSuperuser":false,"defaultGroupId":"\#(isA ? Self.home : Self.other)","groupIds":[\#(groups)]}}"#
        case "/api/v1/groups/all":
            body = isA
                ? #"[{"id":"\#(Self.home)","name":"Maison","currency":"chf"},{"id":"\#(Self.workshop)","name":"Atelier","currency":"eur"}]"#
                : #"[{"id":"\#(Self.other)","name":"Bureau","currency":"chf"}]"#
        case "/api/v1/groups":
            let tenant = request.value(forHTTPHeaderField: "X-Tenant").flatMap(UUID.init(uuidString:))
            let id = tenant ?? (isA ? Self.home : Self.other)
            let name = [Self.home: "Maison", Self.workshop: "Atelier", Self.other: "Bureau"][id] ?? "?"
            body = #"{"id":"\#(id)","name":"\#(name)","currency":"chf"}"#
        case "/api/v1/users/logout":
            status = 204
            body = ""
        default:
            status = 404
            body = #"{"error":"not found"}"#
        }
        if refused { status = 401; body = #"{"error":"unauthorized"}"# }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite("Several servers and collections", .serialized)
struct AccountsTests {
    let defaults = UserDefaults(suiteName: "SwiftBoxTests-\(UUID().uuidString)")!

    private func makeSession(stores: [String: InMemoryTokenStore] = [:]) -> SessionModel {
        SessionModel(makeAuth: FakeHomebox.makeAuth(store: stores), accounts: AccountStore(defaults: defaults),
                     connectivity: ConnectivityModel(monitorNetwork: false))
    }

    @Test func twoServersSeparateTokensAndCaches() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        await session.restore()
        #expect(session.state == .loggedOut)

        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        let first = try #require(session.activeAccount)
        #expect(session.user?.name == "Marie")
        let firstID = session.activationID
        try await session.login(server: "http://b.test", username: "paul@b.test", password: "x")
        let second = try #require(session.activeAccount)
        #expect(session.accounts.count == 2)
        #expect(first.id != second.id)
        #expect(session.user?.name == "Paul")
        #expect(session.activationID != firstID)
        #expect(session.cachingAPI?.cache.directory != OfflineCache.forAccount(first).directory)

        // Each server only ever received its own token.
        let requests = FakeHomebox.lock.withLock { FakeHomebox.requests }
        for request in requests {
            guard let auth = request.value(forHTTPHeaderField: "Authorization") else { continue }
            #expect(auth == "Bearer TOKEN-\(request.url!.host()!)")
        }

        await session.switchAccount(to: first.id)
        #expect(session.activeAccountID == first.id)
        #expect(session.user?.name == "Marie")
        #expect(session.serverURL?.host() == "a.test")

        // Same server and login again: no duplicate.
        try await session.login(server: "a.test/", username: "MARIE@a.test", password: "x")
        #expect(session.accounts.count == 2)

        // The list survives a relaunch.
        let relaunched = SessionModel(makeAuth: FakeHomebox.makeAuth(), accounts: AccountStore(defaults: defaults),
                                      connectivity: ConnectivityModel(monitorNetwork: false))
        #expect(relaunched.accounts.map(\.id) == session.accounts.map(\.id))
        #expect(relaunched.activeAccountID == first.id)
    }

    @Test func collectionsSendXTenantAndKeepTheirOwnCache() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        #expect(session.collections.map(\.name) == ["Atelier", "Maison"])
        #expect(session.currentCollection?.name == "Maison")
        let homeCache = try #require(session.cachingAPI?.cache.directory)

        let workshop = try #require(session.collections.first { $0.name == "Atelier" })
        try await session.switchCollection(to: workshop)
        #expect(session.activeAccount?.tenantID == FakeHomebox.workshop)
        #expect(session.activeAccount?.tenantName == "Atelier")
        #expect(session.client?.tenantID == FakeHomebox.workshop)
        #expect(session.currentCollection?.name == "Atelier")
        #expect(session.cachingAPI?.cache.directory != homeCache)
        let lastGroup = FakeHomebox.lock.withLock { FakeHomebox.requests.last { $0.url?.path() == "/api/v1/groups" } }
        #expect(lastGroup?.value(forHTTPHeaderField: "X-Tenant") == FakeHomebox.workshop.uuidString.lowercased())
        let photo = try #require(session.attachmentURL(entityID: UUID(), attachmentID: UUID()))
        #expect(photo.absoluteString.contains("tenant=\(FakeHomebox.workshop.uuidString.lowercased())"))

        // Back to the default collection: no X-Tenant, the first cache again.
        let home = try #require(session.collections.first { $0.name == "Maison" })
        try await session.switchCollection(to: home)
        #expect(session.activeAccount?.tenantID == nil)
        #expect(session.client?.tenantID == nil)
        #expect(session.cachingAPI?.cache.directory == homeCache)
    }

    @Test func logoutOpensTheNextAccountThenTheLoginScreen() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        let marie = try #require(session.activeAccount)
        try await session.login(server: "http://b.test", username: "paul@b.test", password: "x")
        await session.logout()
        #expect(session.state == .loggedIn)
        #expect(session.activeAccountID == marie.id)
        #expect(session.accounts.count == 1)
        await session.logout()
        #expect(session.state == .loggedOut)
        #expect(session.accounts.isEmpty)
        let logouts = FakeHomebox.lock.withLock { FakeHomebox.requests.filter { $0.url?.path() == "/api/v1/users/logout" } }
        #expect(Set(logouts.compactMap { $0.url?.host() }) == ["a.test", "b.test"])
    }

    @Test func removingAnotherAccountKeepsTheActiveOne() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        let marie = try #require(session.activeAccount)
        try await session.login(server: "http://b.test", username: "paul@b.test", password: "x")
        let paul = try #require(session.activeAccount)
        await session.removeAccount(id: paul.id) // active: refused
        #expect(session.accounts.count == 2)
        await session.removeAccount(id: marie.id)
        #expect(session.accounts.map(\.id) == [paul.id])
        #expect(session.state == .loggedIn && session.user?.name == "Paul")
    }

    @Test func failedLoginLeavesTheCurrentAccount() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        let activation = session.activationID
        FakeHomebox.lock.withLock { FakeHomebox.refused = ["b.test"] }
        await #expect(throws: HomeboxError.self) {
            try await session.login(server: "http://b.test", username: "paul@b.test", password: "faux")
        }
        #expect(session.accounts.count == 1)
        #expect(session.user?.name == "Marie")
        #expect(session.activationID == activation)
        #expect(session.state == .loggedIn)
    }

    @Test func expiredAccountGoesToAPrefilledLogin() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        let marie = try #require(session.activeAccount)
        try await session.login(server: "http://b.test", username: "paul@b.test", password: "x")
        FakeHomebox.lock.withLock { FakeHomebox.refused = ["a.test"] }
        await session.switchAccount(to: marie.id)
        #expect(session.state == .loggedOut)
        #expect(session.loginPrefill?.server == "http://a.test")
        #expect(session.loginPrefill?.username == "marie@a.test")
        #expect(session.loginMessage?.contains("a.test") == true)
        #expect(session.accounts.count == 2) // still listed, to log in again or pick Paul
    }

    @Test func offlineAccountOpensFromItsCache() async throws {
        FakeHomebox.reset()
        let session = makeSession()
        try await session.login(server: "http://a.test", username: "marie@a.test", password: "x")
        let marie = try #require(session.activeAccount)
        try await session.login(server: "http://b.test", username: "paul@b.test", password: "x")
        FakeHomebox.lock.withLock { FakeHomebox.offline = ["a.test"] }
        await session.switchAccount(to: marie.id)
        #expect(session.state == .loggedIn)
        #expect(session.activeAccountID == marie.id)
        #expect(session.user?.name == "Marie") // from the cache
        #expect(session.collections.count == 2)
        #expect(session.connectivity.isOffline)
    }

    /// A session and its relaunch, sharing the token stores (the Keychain).
    private func makeRelaunchPair() -> (SessionModel, () -> SessionModel) {
        let stores = FakeHomebox.StoreBox([:])
        let makeAuth: (String) -> AuthService = { id in AuthService(store: stores.store(for: id), urlSession: FakeHomebox.session) }
        let make = { SessionModel(makeAuth: makeAuth, accounts: AccountStore(defaults: defaults),
                                  connectivity: ConnectivityModel(monitorNetwork: false)) }
        return (make(), make)
    }

    @Test func relaunchShowsTheCacheWithoutWaitingForTheServer() async throws {
        FakeHomebox.reset()
        let (first, relaunch) = makeRelaunchPair()
        try await first.login(server: "http://a.test", username: "marie@a.test", password: "x")
        FakeHomebox.lock.withLock { FakeHomebox.offline = ["a.test"] }

        let session = relaunch()
        await session.restore()
        #expect(session.state == .loggedIn)
        #expect(session.user?.name == "Marie") // from the cache
        #expect(session.collections.count == 2)
        await session.revalidation?.value
        #expect(session.state == .loggedIn)
        #expect(session.connectivity.isOffline)
    }

    @Test func relaunchRefreshesTheUserInTheBackground() async throws {
        FakeHomebox.reset()
        let (first, relaunch) = makeRelaunchPair()
        try await first.login(server: "http://a.test", username: "marie@a.test", password: "x")
        FakeHomebox.lock.withLock { FakeHomebox.requests = [] }

        let session = relaunch()
        await session.restore()
        let activation = session.activationID
        await session.revalidation?.value
        #expect(session.state == .loggedIn)
        #expect(session.activationID == activation) // the inventory is not rebuilt
        #expect(session.currentCollection?.name == "Maison")
        let paths = FakeHomebox.lock.withLock { FakeHomebox.requests.compactMap { $0.url?.path() } }
        #expect(paths.contains("/api/v1/users/self"))
        #expect(!session.connectivity.isOffline)
    }

    @Test func relaunchWithARefusedSessionGoesToAPrefilledLogin() async throws {
        FakeHomebox.reset()
        let (first, relaunch) = makeRelaunchPair()
        try await first.login(server: "http://a.test", username: "marie@a.test", password: "x")
        FakeHomebox.lock.withLock { FakeHomebox.refused = ["a.test"] }

        let session = relaunch()
        await session.restore()
        #expect(session.state == .loggedIn)
        await session.revalidation?.value
        #expect(session.state == .loggedOut)
        #expect(session.loginPrefill?.username == "marie@a.test")
        #expect(session.loginMessage?.contains("a.test") == true)
    }

    @Test func legacySessionBecomesTheFirstAccount() async throws {
        FakeHomebox.reset()
        let legacy = InMemoryTokenStore(StoredSession(serverURL: URL(string: "http://a.test")!, token: "TOKEN-a.test",
                                                      attachmentToken: "ATT", expiresAt: .distantFuture))
        let session = makeSession(stores: [SavedAccount.legacyID: legacy])
        await session.restore()
        #expect(session.state == .loggedIn)
        #expect(session.activeAccountID == SavedAccount.legacyID)
        #expect(session.activeAccount?.name == "Marie")
        // Same folder as before multi-server support: queued changes survive.
        let account = try #require(session.activeAccount)
        #expect(OfflineCache.forAccount(account).directory.lastPathComponent == "a.test")
        await session.logout()
    }
}
