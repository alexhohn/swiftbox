import Foundation

/// Owns the current session: logs in, persists the token, renews it and
/// hands out an `APIClient` bound to the stored token.
public actor AuthService {
    private let store: TokenStore
    private let urlSession: URLSession
    private var session: StoredSession?

    /// Renew the token when it expires within this interval.
    public var refreshThreshold: TimeInterval = 24 * 3600

    public init(store: TokenStore = KeychainTokenStore(), urlSession: URLSession = .shared) {
        self.store = store
        self.urlSession = urlSession
        self.session = try? store.load()
    }

    public var currentSession: StoredSession? { session }

    public var isLoggedIn: Bool {
        guard let session else { return false }
        return !session.isExpired
    }

    /// Checks that `serverURL` hosts a Homebox API, then logs in.
    @discardableResult
    public func login(serverURL: URL, username: String, password: String, stayLoggedIn: Bool = true) async throws -> StoredSession {
        let client = APIClient(serverURL: serverURL, session: urlSession)
        _ = try await client.status()
        let response = try await client.login(LoginForm(username: username, password: password, stayLoggedIn: stayLoggedIn))
        let newSession = StoredSession(
            serverURL: serverURL,
            token: response.rawToken,
            attachmentToken: response.attachmentToken,
            expiresAt: response.expiresAt
        )
        try store.save(newSession)
        session = newSession
        return newSession
    }

    /// Renews the token if it is close to expiry. Returns the session in use.
    @discardableResult
    public func refreshIfNeeded(now: Date = Date()) async throws -> StoredSession? {
        guard var current = session else { return nil }
        guard current.expiresAt.timeIntervalSince(now) < refreshThreshold else { return current }
        let response = try await makeClient().refresh()
        current.token = AuthToken.stripBearer(response.raw)
        current.attachmentToken = response.attachmentToken
        current.expiresAt = response.expiresAt
        try store.save(current)
        session = current
        return current
    }

    /// Renews the token now (e.g. after a 401). Throws `unauthorized` when
    /// the server refuses: the session is over and the user must log in.
    @discardableResult
    public func refresh() async throws -> StoredSession {
        guard session != nil else { throw HomeboxError.unauthorized(message: nil) }
        guard let renewed = try await refreshIfNeeded(now: .distantFuture) else {
            throw HomeboxError.unauthorized(message: nil)
        }
        return renewed
    }

    public func logout() async {
        if session != nil {
            try? await makeClient().logout()
        }
        try? store.clear()
        session = nil
    }

    /// Forgets the session locally (e.g. after a 401).
    public func invalidate() {
        try? store.clear()
        session = nil
    }

    /// A client that reads the token from this service on every request,
    /// scoped to a collection when `tenantID` is set.
    public func makeClient(tenantID: UUID? = nil) throws -> APIClient {
        guard let serverURL = session?.serverURL else { throw HomeboxError.unauthorized(message: "Not logged in") }
        return APIClient(serverURL: serverURL, session: urlSession, tenantID: tenantID) { [weak self] in
            await self?.session?.token
        }
    }
}
