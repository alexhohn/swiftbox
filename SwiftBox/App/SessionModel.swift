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
    /// Server and login to prefill after a session expired.
    private(set) var loginPrefill: (server: String, username: String)?

    /// Saved accounts (several servers, or several logins on one server).
    private(set) var accounts: [SavedAccount] = []
    private(set) var activeAccountID: String?
    var activeAccount: SavedAccount? { accounts.first { $0.id == activeAccountID } }
    /// Collections (Homebox groups) of the active account; the picker shows
    /// when there are several.
    private(set) var collections: [HomeboxGroup] = []
    /// The collection the inventory screens show.
    private(set) var currentCollection: HomeboxGroup?
    /// Changes on every account or collection switch: the main view is
    /// rebuilt with an empty inventory.
    private(set) var activationID = UUID()

    /// Short timeouts: an unreachable server should switch to the offline
    /// cache quickly, not after the 60 s default.
    nonisolated static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// The active account's token.
    private var auth: AuthService
    private let accountStore: AccountStore
    private let makeAuth: (String) -> AuthService
    private var auths: [String: AuthService] = [:]
    static let keychainService = "app.swiftbox.session"

    /// - Parameters:
    ///   - auth: one session for every account (tests and previews). By
    ///     default each account has its own Keychain item.
    ///   - makeAuth: the session of each account ID (tests).
    init(
        auth: AuthService? = nil,
        makeAuth: ((String) -> AuthService)? = nil,
        accounts: AccountStore? = nil,
        connectivity: ConnectivityModel = ConnectivityModel()
    ) {
        if let auth {
            self.makeAuth = { _ in auth }
        } else if let makeAuth {
            self.makeAuth = makeAuth
        } else {
            self.makeAuth = { id in
                AuthService(store: KeychainTokenStore(service: SessionModel.keychainService, account: id), urlSession: SessionModel.urlSession)
            }
        }
        accountStore = accounts ?? AccountStore()
        self.auth = self.makeAuth(accountStore.activeID ?? SavedAccount.legacyID)
        self.connectivity = connectivity
        self.accounts = accountStore.accounts
        self.activeAccountID = accountStore.activeID
        connectivity.onReconnect = { [weak self] in
            Task { await self?.cachingAPI?.flushPendingIfNeeded() }
        }
    }

    var lastServerURL: String { accountStore.lastServerURL }

    private func authService(for id: String) -> AuthService {
        if let auth = auths[id] { return auth }
        let auth = makeAuth(id)
        auths[id] = auth
        return auth
    }

    private func syncAccounts() {
        accounts = accountStore.accounts
        activeAccountID = accountStore.activeID
    }

    /// Background check of the session opened from the cache at launch
    /// (awaited by tests).
    private(set) var revalidation: Task<Void, Never>?

    func restore() async {
        guard state == .loading else { return }
        await adoptLegacySessionIfNeeded()
        guard let account = accountStore.active else {
            state = .loggedOut
            return
        }
        // Show the cached inventory at once; the server (maybe slow or
        // behind a VPN that is still connecting) is checked in the background.
        if await openFromCache(account) {
            revalidation = Task { await revalidate(account) }
            return
        }
        await open(account)
        if state == .loading { state = .loggedOut }
    }

    /// Opens an account without any request, when its token is still valid
    /// and its user is cached. Returns `false` when the server must answer first.
    private func openFromCache(_ account: SavedAccount) async -> Bool {
        let auth = authService(for: account.id)
        guard await auth.isLoggedIn,
              OfflineCache.forAccount(account).load(User.self, key: "user") != nil else { return false }
        do {
            try await activate(account, auth: auth, fetchUser: false)
            return true
        } catch {
            return false
        }
    }

    /// After `openFromCache`: renews the token if needed, refreshes the user
    /// and collections, and ends the session if the server refuses it.
    /// Does nothing once another account or collection was opened.
    private func revalidate(_ account: SavedAccount) async {
        let auth = authService(for: account.id)
        let activation = activationID
        do {
            try await auth.refreshIfNeeded()
            guard activationID == activation, let client else { return }
            let user = try await client.currentUser()
            guard activationID == activation else { return }
            attachmentToken = await auth.currentSession?.attachmentToken ?? attachmentToken
            applyProfile(user)
            await loadCollections()
        } catch HomeboxError.unauthorized {
            guard activationID == activation else { return }
            await sessionEnded(for: account, auth: auth)
        } catch {
            guard activationID == activation, let error = error as? HomeboxError, error.isOffline else { return }
            connectivity.requestFailedOffline(cachedAt: nil)
        }
    }

    /// Before multi-server support the token was the Keychain item
    /// `"default"`: list it as the first account.
    private func adoptLegacySessionIfNeeded() async {
        guard accountStore.accounts.isEmpty else { return }
        let legacy = authService(for: SavedAccount.legacyID)
        guard let stored = await legacy.currentSession else { return }
        accountStore.save(SavedAccount(id: SavedAccount.legacyID, serverURL: stored.serverURL, username: ""))
        accountStore.activate(SavedAccount.legacyID)
        syncAccounts()
    }

    /// Opens a saved account: renews its token if needed, falls back to its
    /// offline cache when the server cannot be reached, and goes to the
    /// login screen (prefilled) when its session is over.
    private func open(_ account: SavedAccount) async {
        let auth = authService(for: account.id)
        guard await auth.isLoggedIn else {
            await sessionEnded(for: account, auth: auth)
            return
        }
        do {
            try await auth.refreshIfNeeded()
            try await activate(account, auth: auth)
        } catch HomeboxError.unauthorized {
            await sessionEnded(for: account, auth: auth)
        } catch {
            // Offline or server unreachable: keep the session and show the cache.
            try? await activate(account, auth: auth, fetchUser: false)
            if let error = error as? HomeboxError, error.isOffline {
                connectivity.requestFailedOffline(cachedAt: nil)
            }
        }
    }

    private func sessionEnded(for account: SavedAccount, auth: AuthService) async {
        await auth.invalidate()
        accountStore.activate(account.id)
        syncAccounts()
        self.auth = auth
        resetSessionState()
        loginPrefill = (account.serverURL.absoluteString, account.username)
        if state != .loading {
            loginMessage = String(localized: "Your session on \(account.serverLabel) has expired. Please log in again.")
        }
        state = .loggedOut
    }

    private func resetSessionState() {
        cachingAPI = nil
        client = nil
        attachmentToken = nil
        user = nil
        serverURL = nil
        collections = []
        currentCollection = nil
    }

    /// Logs in and makes that account the active one. The same server and
    /// login reuse their saved account; anything else adds one. On failure
    /// the current session stays as it was.
    func login(server: String, username: String, password: String) async throws {
        let url = try APIClient.normalizeServerURL(server)
        let id = accountStore.idForLogin(serverURL: url, username: username)
        let newAuth = authService(for: id)
        try await newAuth.login(serverURL: url, username: username, password: password)
        accountStore.lastServerURL = url.absoluteString
        var account = accountStore.account(id: id) ?? SavedAccount(id: id, serverURL: url, username: username)
        account.serverURL = url
        account.username = username
        try await activate(account, auth: newAuth)
    }

    /// Switches to another saved account.
    func switchAccount(to id: String) async {
        guard id != activeAccountID || state != .loggedIn, let account = accountStore.account(id: id) else { return }
        await open(account)
    }

    /// Shows another collection of the active account (`X-Tenant`).
    func switchCollection(to group: HomeboxGroup) async throws {
        guard var account = activeAccount, group.id != currentCollection?.id else { return }
        // The default collection keeps `nil`, so its cache stays where it was.
        account.tenantID = group.id == user?.defaultGroupId ? nil : group.id
        account.tenantName = group.name
        try await activate(account, auth: auth)
    }

    /// Logs out the active account (server, Keychain, cache) and opens the
    /// next saved one, if any.
    func logout() async {
        if isDemo {
            // Leave the demo: nothing to tell the server, nothing stored.
            previewAPI = nil
            isDemo = false
            state = .loggedOut
            return
        }
        guard let account = activeAccount else {
            await auth.logout()
            resetSessionState()
            state = .loggedOut
            return
        }
        await remove(account)
        resetSessionState()
        loginPrefill = nil
        if let next = accountStore.accounts.first {
            await open(next)
        } else {
            state = .loggedOut
        }
    }

    /// Logs out a saved account that is not the active one.
    func removeAccount(id: String) async {
        guard id != activeAccountID, let account = accountStore.account(id: id) else { return }
        await remove(account)
    }

    private func remove(_ account: SavedAccount) async {
        await authService(for: account.id).logout()
        auths[account.id] = nil
        OfflineCache.removeAll(for: account)
        accountStore.remove(id: account.id)
        syncAccounts()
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
        if let account = activeAccount { loginPrefill = (account.serverURL.absoluteString, account.username) }
        resetSessionState()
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

    /// Builds the client and cache of an account (and collection), then
    /// makes it the active one. Nothing changes if fetching the user fails.
    private func activate(_ account: SavedAccount, auth: AuthService, fetchUser: Bool = true) async throws {
        let client = try await auth.makeClient(tenantID: account.tenantID)
        let cache = OfflineCache.forAccount(account)
        let user: User?
        if fetchUser {
            user = try await client.currentUser()
        } else {
            user = cache.load(User.self, key: "user")?.value
        }
        let stored = await auth.currentSession

        self.auth = auth
        self.client = client
        serverURL = stored?.serverURL ?? account.serverURL
        attachmentToken = stored?.attachmentToken
        cachingAPI = CachingInventoryAPI(base: client, cache: cache, connectivity: connectivity)
        if fetchUser, let user { cache.save(user, key: "user") }
        self.user = user

        var account = account
        account.name = user?.name ?? account.name
        account.email = user?.email ?? account.email
        accountStore.save(account)
        accountStore.activate(account.id)
        syncAccounts()

        collections = cache.load([HomeboxGroup].self, key: OfflineCache.collectionsKey)?.value ?? []
        currentCollection = cache.load(HomeboxGroup.self, key: OfflineCache.groupKey)?.value
        loginMessage = nil
        loginPrefill = nil
        activationID = UUID()
        state = .loggedIn
        if fetchUser { await loadCollections() }
    }

    /// Keeps the visible name and email in sync after a profile edit.
    func applyProfile(_ user: User) {
        self.user = user
        cachingAPI?.cache.save(user, key: "user")
        guard var account = activeAccount else { return }
        account.name = user.name
        account.email = user.email
        accountStore.save(account)
        syncAccounts()
    }

    /// Rebuilds the session after a collection was created, renamed or
    /// deleted. Deleting the selected collection resets it to the server's
    /// default one; the server reassigns the user's default group itself.
    func reloadAfterCollectionChange(deletedCurrent: Bool = false) async throws {
        guard var account = activeAccount else { return }
        if deletedCurrent, account.tenantID != nil {
            account.tenantID = nil
            account.tenantName = nil
        }
        try await activate(account, auth: auth)
    }

    /// Lists the account's collections (cached for offline use).
    func loadCollections() async {
        guard let client, let cache = cachingAPI?.cache else { return }
        if let groups = try? await client.groups() {
            collections = groups.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            cache.save(collections, key: OfflineCache.collectionsKey)
        }
        if let group = try? await client.group() {
            currentCollection = group
            cache.save(group, key: OfflineCache.groupKey)
            if var account = activeAccount, account.tenantName != group.name, account.tenantID != nil {
                account.tenantName = group.name
                accountStore.save(account)
                syncAccounts()
            }
        }
    }
}
