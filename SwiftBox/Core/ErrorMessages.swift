import Foundation
import HomeboxKit

/// Clear, user-facing messages (French via the string catalog).
enum ErrorMessages {
    static func message(for error: Error) -> String {
        if let error = error as? HomeboxError { return message(for: error) }
        if let error = error as? LocalizedError, let description = error.errorDescription { return description }
        return error.localizedDescription
    }

    static func message(for error: HomeboxError) -> String {
        switch error {
        case .notHomeboxAPI(_, _, let url):
            if let host = url?.host() {
                return String(localized: "The server did not answer like Homebox (redirected to \(host)). A proxy or a login page is probably in front of it.")
            }
            return String(localized: "The server did not answer like Homebox. A proxy or a login page is probably in front of it.")
        case .invalidServerURL:
            return String(localized: "This server address is not valid.")
        case .server(let status, let message) where error.kind == .other:
            return message.map { String(localized: "The server refused the request (\(status)): \($0)") }
                ?? String(localized: "The server refused the request (\(status)).")
        default:
            break
        }
        switch error.kind {
        case .network:
            return String(localized: "Cannot reach the server. Check your connection or the server address.")
        case .sessionExpired:
            return String(localized: "Your session has expired. Please log in again.")
        case .forbidden:
            return String(localized: "You do not have permission to do this.")
        case .notFound:
            return String(localized: "This item no longer exists on the server.")
        case .serverError:
            return String(localized: "The server ran into a problem. Try again in a moment.")
        case .decoding:
            return String(localized: "The server sent an unexpected answer. Your Homebox version may not be supported.")
        case .notHomebox, .invalidURL, .other:
            return error.localizedDescription
        }
    }
}
