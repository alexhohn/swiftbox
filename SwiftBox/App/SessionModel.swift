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

    /// The API used by the inventory screens (a fake one in previews).
    var api: (any InventoryAPI)? { previewAPI ?? client }
    private var previewAPI: (any InventoryAPI)?

    private let auth: AuthService
    private static let lastServerKey = "lastServerURL"

    init(auth: AuthService = AuthService(store: KeychainTokenStore(service: "app.swiftbox.session"))) {
        self.auth = auth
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
            // Offline or server unreachable: keep the session, show cached-less UI.
            try? await activate(fetchUser: false)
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
        await auth.logout()
        client = nil
        attachmentToken = nil
        user = nil
        state = .loggedOut
    }

    /// Authenticated URL of an attachment (photo or thumbnail), for `AsyncImage`.
    func attachmentURL(entityID: UUID, attachmentID: UUID) -> URL? {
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
            return error.localizedDescription
        }
    }

    /// Call when a request fails with 401.
    func handleUnauthorized() async {
        guard previewAPI == nil else { return }
        await auth.invalidate()
        client = nil
        attachmentToken = nil
        user = nil
        state = .loggedOut
    }

    /// A logged-in session backed by a fake API, for previews and UI tests.
    static func preview(api: any InventoryAPI, user: User? = nil) -> SessionModel {
        let model = SessionModel(auth: AuthService(store: InMemoryTokenStore()))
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
        if fetchUser { user = try await client.currentUser() }
        state = .loggedIn
    }
}
