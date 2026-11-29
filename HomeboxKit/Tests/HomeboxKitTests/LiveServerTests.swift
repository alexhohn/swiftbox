import Foundation
import Testing
@testable import HomeboxKit

/// Opt-in tests against a running Homebox server:
/// HOMEBOX_IT_URL=http://localhost:7799 HOMEBOX_IT_USER=... HOMEBOX_IT_PASSWORD=... swift test
@Suite("Live server", .enabled(if: ProcessInfo.processInfo.environment["HOMEBOX_IT_URL"] != nil))
struct LiveServerTests {
    @Test func loginListAndTree() async throws {
        let env = ProcessInfo.processInfo.environment
        let auth = AuthService(store: InMemoryTokenStore())
        try await auth.login(
            serverURL: try APIClient.normalizeServerURL(env["HOMEBOX_IT_URL"]!),
            username: env["HOMEBOX_IT_USER"] ?? "", password: env["HOMEBOX_IT_PASSWORD"] ?? ""
        )
        let client = try await auth.makeClient()
        let user = try await client.currentUser()
        let page = try await client.entities(EntityQuery(pageSize: 100))
        let tree = try await client.tree()
        print("user:", user.email, "items:", page.total, page.items.map(\.name))
        print("tree:", tree.map { "\($0.name) > \($0.children.map(\.name))" })
        #expect(page.total > 0)
        for item in page.items.prefix(20) {
            let entity = try await client.entity(id: item.id)
            if !entity.attachments.isEmpty { print("photo:", entity.name, entity.attachments.map(\.type)) }
        }
    }
}
