import Foundation
import HomeboxKit

/// "Test" button of the login and settings screens: reaches `/v1/status`
/// without logging in and reports the server version.
enum ConnectionTest {
    enum Outcome: Equatable {
        case success(String)
        case failure(String)

        var message: String {
            switch self {
            case .success(let text), .failure(let text): text
            }
        }
    }

    static func run(server: String, session: URLSession = SessionModel.urlSession) async -> Outcome {
        do {
            let url = try APIClient.normalizeServerURL(server)
            let status = try await APIClient(serverURL: url, session: session, retryPolicy: .none).status()
            return .success(String(localized: "Connected to \(status.title) \(status.build.version)."))
        } catch {
            return .failure(ErrorMessages.message(for: error))
        }
    }

    /// Tailscale address (MagicDNS name or 100.64.0.0/10 IP).
    static func isTailscale(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if host.hasSuffix(".ts.net") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        return parts.count == 4 && parts[0] == 100 && (64...127).contains(parts[1])
    }
}
