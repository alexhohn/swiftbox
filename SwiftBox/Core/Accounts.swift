import Foundation
import HomeboxKit

/// A server account the user logged in to. The token lives in the Keychain
/// under `id` (one item per account); this record holds what the Settings
/// list shows and the collection picked for it.
struct SavedAccount: Codable, Hashable, Identifiable, Sendable {
    /// Keychain account name. `"default"` for the account created before
    /// SwiftBox supported several, so its token and cache are kept.
    var id: String
    var serverURL: URL
    /// What was typed in the login form, to recognize the same account.
    var username: String
    var name: String?
    var email: String?
    /// Collection sent as `X-Tenant`; `nil` is the user's default one.
    var tenantID: UUID?
    var tenantName: String?

    static let legacyID = "default"

    /// "homebox.local:7745"
    var serverLabel: String {
        let host = serverURL.host() ?? serverURL.absoluteString
        return serverURL.port.map { "\(host):\($0)" } ?? host
    }

    /// Same server (scheme, host, port) and same login.
    func matches(serverURL other: URL, username otherName: String) -> Bool {
        serverURL.normalizedForComparison == other.normalizedForComparison
            && username.caseInsensitiveCompare(otherName) == .orderedSame
    }
}

private extension URL {
    var normalizedForComparison: String {
        var string = absoluteString.lowercased()
        while string.hasSuffix("/") { string.removeLast() }
        return string
    }
}

/// The saved accounts and which one is active, in `UserDefaults` (no
/// secrets: tokens stay in the Keychain).
@MainActor
final class AccountStore {
    private let defaults: UserDefaults
    private static let accountsKey = "accounts"
    private static let activeKey = "activeAccountID"

    private(set) var accounts: [SavedAccount]
    private(set) var activeID: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        accounts = defaults.data(forKey: Self.accountsKey)
            .flatMap { try? JSONDecoder().decode([SavedAccount].self, from: $0) } ?? []
        activeID = defaults.string(forKey: Self.activeKey)
        if let activeID, !accounts.contains(where: { $0.id == activeID }) { self.activeID = accounts.first?.id }
    }

    var active: SavedAccount? { accounts.first { $0.id == activeID } }

    /// Prefills the login form.
    var lastServerURL: String {
        get { defaults.string(forKey: Self.lastServerKey) ?? "" }
        set { defaults.set(newValue, forKey: Self.lastServerKey) }
    }
    private static let lastServerKey = "lastServerURL"

    func account(id: String) -> SavedAccount? { accounts.first { $0.id == id } }

    /// The ID to log in with: the existing account for this server and
    /// login, or a new one.
    func idForLogin(serverURL: URL, username: String) -> String {
        accounts.first { $0.matches(serverURL: serverURL, username: username) }?.id ?? UUID().uuidString
    }

    /// Adds or replaces (same ID) an account, keeping its place in the list.
    func save(_ account: SavedAccount) {
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = account
        } else {
            accounts.append(account)
        }
        persist()
    }

    func activate(_ id: String?) {
        activeID = id
        persist()
    }

    func remove(id: String) {
        accounts.removeAll { $0.id == id }
        if activeID == id { activeID = nil }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(accounts) { defaults.set(data, forKey: Self.accountsKey) }
        defaults.set(activeID, forKey: Self.activeKey)
    }
}
