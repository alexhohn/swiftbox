import Foundation
import Testing
@testable import HomeboxKit

private func object(_ data: Data?) throws -> [String: Any] {
    let data = try #require(data)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

extension APIClientTests {
    private func tagClient(status: Int = 200, body: Data) -> APIClient {
        let session = MockURLProtocol.session { _ in .init(status: status, body: body) }
        return APIClient(serverURL: server, session: session) { "T" }
    }

    private var lastTagRequest: URLRequest? { MockURLProtocol.lock.withLock { MockURLProtocol.requests.last } }

    private func firstTag() throws -> HomeboxKit.Tag {
        try #require(try decode([HomeboxKit.Tag].self, "tags").first)
    }

    @Test func createTagSendsNameAndColor() async throws {
        let tag = try firstTag()
        let reply = try HomeboxCoding.makeEncoder().encode(tag)
        _ = try await tagClient(status: 201, body: reply).createTag(TagCreate(name: "Outils", color: "#0F766E"))
        let request = try #require(lastTagRequest)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/api/v1/tags")
        let sent = try object(body(of: request))
        #expect(sent["name"] as? String == "Outils")
        #expect(sent["color"] as? String == "#0F766E")
        #expect(sent["parentId"] == nil)
    }

    @Test func updateTagKeepsOtherFields() async throws {
        let tag = try firstTag()
        var update = TagUpdate(tag: tag)
        update.name = "Renommée"
        _ = try await tagClient(body: try HomeboxCoding.makeEncoder().encode(tag)).updateTag(update)
        let request = try #require(lastTagRequest)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path() == "/api/v1/tags/\(tag.id.uuidString.lowercased())")
        let sent = try object(body(of: request))
        #expect(sent["name"] as? String == "Renommée")
        #expect(sent["color"] as? String == tag.color)
        #expect(sent["description"] as? String == tag.description)
    }

    @Test func deleteTagAccepts204() async throws {
        let id = UUID()
        try await tagClient(status: 204, body: Data()).deleteTag(id: id)
        let request = try #require(lastTagRequest)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path() == "/api/v1/tags/\(id.uuidString.lowercased())")
    }

    @Test func setTagsPatchesOnlyTags() async throws {
        let id = UUID()
        let tags = [UUID(), UUID()]
        _ = try await tagClient(body: try fixture("entity-item")).setTags(tags, on: id)
        let sent = try object(body(of: try #require(lastTagRequest)))
        #expect(Set(sent.keys) == ["id", "tagIds"])
        #expect(sent["tagIds"] as? [String] == tags.map(\.uuidString))
        // An empty list clears the tags (nil would leave them unchanged).
        _ = try await tagClient(body: try fixture("entity-item")).setTags([], on: id)
        #expect(try object(body(of: try #require(lastTagRequest)))["tagIds"] as? [String] == [])
    }
}
