import Foundation
import Testing
@testable import HomeboxKit

extension APIClientTests {
    @Test func tenantHeaderOnEveryRequestWhenSet() async throws {
        let tenant = UUID()
        let session = MockURLProtocol.session { _ in .init(status: 200, body: try! fixture("tags")) }
        let scoped = APIClient(serverURL: server, session: session, tenantID: tenant) { "TOKEN" }
        _ = try await scoped.tags()
        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.value(forHTTPHeaderField: "X-Tenant") == tenant.uuidString.lowercased())

        let plain = APIClient(serverURL: server, session: session) { "TOKEN" }
        _ = try await plain.tags()
        let second = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(second.value(forHTTPHeaderField: "X-Tenant") == nil)
    }

    @Test func attachmentURLCarriesTheTenant() throws {
        let tenant = UUID()
        let client = APIClient(serverURL: server, tenantID: tenant)
        let url = client.attachmentURL(entityID: UUID(), attachmentID: UUID(), attachmentToken: "ATT")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.contains(URLQueryItem(name: "access_token", value: "ATT")))
        #expect(items.contains(URLQueryItem(name: "tenant", value: tenant.uuidString.lowercased())))
        let plain = APIClient(serverURL: server).attachmentURL(entityID: UUID(), attachmentID: UUID(), attachmentToken: "ATT")
        #expect(!plain.absoluteString.contains("tenant="))
    }

    @Test func groupsListsCollections() async throws {
        let json = #"[{"id":"bc62163e-6101-4163-bb70-d2f9ce55af3b","name":"Maison","currency":"chf","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z"},{"id":"e40ce38b-b038-419f-a4d4-4cab9f9d3091","name":"Atelier"}]"#
        let session = MockURLProtocol.session { request in
            #expect(request.url?.path() == "/api/v1/groups/all")
            return .init(status: 200, body: Data(json.utf8))
        }
        let groups = try await APIClient(serverURL: server, session: session) { "TOKEN" }.groups()
        #expect(groups.map(\.name) == ["Maison", "Atelier"])
        #expect(groups.last?.currency == nil)
    }
}
