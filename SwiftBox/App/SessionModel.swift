import Foundation
import HomeboxKit
import Observation

/// UI-facing session state, backed by `AuthService` (token in the Keychain).
@MainActor
@Observable
final class SessionModel {
    enum State { case loading, loggedOut, loggedIn }

    private(set) var state: State = .loading
    private(set) var user: User?
    private(set) var serverURL: URL?
    private(set) var client: APIClient?
    private(set) var attachmentToken: String?
    /// One-off message shown over the tabs (e.g. a partial failure).
    var toast: String?

    /// The API used by the inventory screens: the server client behind an
    /// offline cache (a fake one in previews).
    var api: (any InventoryAPI)? { previewAPI ?? cachingAPI }
    private var previewAPI: (any InventoryAPI)?
    private(set) var cachingAPI: CachingInventoryAPI?
    let connectivity: ConnectivityModel
    /// Shown on the login screen after the session ended (e.g. expired).
    var loginMessage: String?

    /// Short timeouts: an unreachable server should switch to the offline
    /// cache quickly, not after the 60 s default.
    nonisolated static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    private let auth: AuthService
    private static let lastServerKey = "lastServerURL"

    init(
        auth: AuthService = AuthService(store: KeychainTokenStore(service: "app.swiftbox.session"), urlSession: SessionModel.urlSession),
        connectivity: ConnectivityModel = ConnectivityModel()
    ) {
        self.auth = auth
        self.connectivity = connectivity
        connectivity.onReconnect = { [weak self] in
            Task { await self?.cachingAPI?.flushPendingIfNeeded() }
        }
    }

    var lastServerURL: String {
        UserDefaults.standard.string(forKey: Self.lastServerKey) ?? ""
    }

    func restore() async {
        guard state == .loading else { return }
        guard await auth.isLoggedIn else {
            state = .loggedOut
            return
        }
        do {
            try await auth.refreshIfNeeded()
            try await activate()
        } catch HomeboxError.unauthorized {
            await auth.invalidate()
            state = .loggedOut
        } catch {
            // Offline or server unreachable: keep the session and show the cache.
            try? await activate(fetchUser: false)
            if let error = error as? HomeboxError, error.isOffline {
                connectivity.requestFailedOffline(cachedAt: nil)
            }
        }
    }

    func login(server: String, username: String, password: String) async throws {
        let url = try APIClient.normalizeServerURL(server)
        try await auth.login(serverURL: url, username: username, password: password)
        UserDefaults.standard.set(url.absoluteString, forKey: Self.lastServerKey)
        try await activate()
    }

    /// Logs out on the server and deletes the token from the Keychain.
    func logout() async {
        if isDemo {
            // Leave the demo: nothing to tell the server, nothing stored.
            previewAPI = nil
            isDemo = false
            state = .loggedOut
            return
        }
        await auth.logout()
        cachingAPI?.cache.clear()
        cachingAPI = nil
        client = nil
        attachmentToken = nil
        user = nil
        state = .loggedOut
    }

    /// Authenticated URL of an attachment (photo or thumbnail), for `AsyncImage`.
    func attachmentURL(entityID: UUID, attachmentID: UUID) -> URL? {
        if isDemo { return nil } // demo images come from the in-memory API
        if let previewAPI { return previewAPI.attachmentURL(entityID: entityID, attachmentID: attachmentID, attachmentToken: "") }
        guard let client, let attachmentToken else { return nil }
        return client.attachmentURL(entityID: entityID, attachmentID: attachmentID, attachmentToken: attachmentToken)
    }

    /// Runs an API call, turning a 401 into a logout. Returns a user-facing
    /// error message, or `nil` on success or cancellation.
    @discardableResult
    func run(_ operation: @MainActor (any InventoryAPI) async throws -> Void) async -> String? {
        guard let api else { return nil }
        do {
            try await operation(api)
            return nil
        } catch HomeboxError.unauthorized where previewAPI == nil {
            // The token may just have expired: renew it once and retry.
            do {
                attachmentToken = try await auth.refresh().attachmentToken
                try await operation(api)
                return nil
            } catch {
                return await message(for: error)
            }
        } catch {
            return await message(for: error)
        }
    }

    /// User-facing message for an error, `nil` for cancellations.
    func message(for error: Error) async -> String? {
        switch error {
        case is CancellationError:
            return nil
        case let error as URLError where error.code == .cancelled:
            return nil
        case HomeboxError.unauthorized:
            await handleUnauthorized()
            return nil
        default:
            return ErrorMessages.message(for: error)
        }
    }

    /// Call when a request fails with 401.
    func handleUnauthorized() async {
        guard previewAPI == nil else { return }
        await auth.invalidate()
        loginMessage = String(localized: "Your session has expired. Please log in again.")
        cachingAPI = nil
        client = nil
        attachmentToken = nil
        user = nil
        state = .loggedOut
    }

    /// A logged-in session backed by a fake API, for previews and UI tests.
    /// Demo mode: sample data in memory, no network, nothing saved.
    private(set) var isDemo = false

    /// "Try with demo data" on the login screen (also for App Review).
    func startDemo() {
        previewAPI = MockInventoryAPI.demo()
        isDemo = true
        serverURL = nil
        user = nil
        loginMessage = nil
        state = .loggedIn
    }

    static func demo() -> SessionModel {
        let model = SessionModel(auth: AuthService(store: InMemoryTokenStore()), connectivity: ConnectivityModel(monitorNetwork: false))
        model.startDemo()
        return model
    }

    static func preview(api: any InventoryAPI, user: User? = nil) -> SessionModel {
        let model = SessionModel(auth: AuthService(store: InMemoryTokenStore()), connectivity: ConnectivityModel(monitorNetwork: false))
        model.previewAPI = api
        model.user = user
        model.serverURL = URL(string: "http://homebox.local:7745")
        model.state = .loggedIn
        return model
    }

    private func activate(fetchUser: Bool = true) async throws {
        let client = try await auth.makeClient()
        self.client = client
        let stored = await auth.currentSession
        serverURL = stored?.serverURL
        attachmentToken = stored?.attachmentToken
        let cache = OfflineCache.forServer(stored?.serverURL ?? client.baseURL)
        cachingAPI = CachingInventoryAPI(base: client, cache: cache, connectivity: connectivity)
        if fetchUser {
            let user = try await client.currentUser()
            self.user = user
            cache.save(user, key: "user")
        } else {
            user = cache.load(User.self, key: "user")?.value
        }
        loginMessage = nil
        state = .loggedIn
    }
}
