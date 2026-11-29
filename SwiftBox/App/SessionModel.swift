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

    func logout() async {
        await auth.logout()
        client = nil
        user = nil
        state = .loggedOut
    }

    /// Call when a request fails with 401.
    func handleUnauthorized() async {
        await auth.invalidate()
        client = nil
        user = nil
        state = .loggedOut
    }

    private func activate(fetchUser: Bool = true) async throws {
        let client = try await auth.makeClient()
        self.client = client
        serverURL = await auth.currentSession?.serverURL
        if fetchUser { user = try await client.currentUser() }
        state = .loggedIn
    }
}
