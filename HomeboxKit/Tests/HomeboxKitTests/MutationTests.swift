import Foundation
import Testing
@testable import HomeboxKit

private func json(_ data: Data?) throws -> [String: Any] {
    let data = try #require(data)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

// Same (serialized) suite as the other MockURLProtocol tests.
extension APIClientTests {
    private func client(_ status: Int = 200, _ fixtureName: String = "entity-item") -> APIClient {
        let session = MockURLProtocol.session { _ in .init(status: status, body: try! fixture(fixtureName)) }
        return APIClient(serverURL: server, session: session) { "TOKEN" }
    }

    private var lastRequest: URLRequest? { MockURLProtocol.lock.withLock { MockURLProtocol.requests.last } }

    @Test func createEntityOmitsUnsetIDs() async throws {
        let parent = UUID()
        let tag = UUID()
        let created = try await client(201).createEntity(EntityCreate(name: "Perceuse", quantity: 2, parentId: parent, tagIds: [tag]))
        #expect(created.name == "Cordless drill") // fixture
        let request = try #require(lastRequest)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/api/v1/entities")
        let sent = try json(body(of: request))
        #expect(sent["name"] as? String == "Perceuse")
        #expect(sent["quantity"] as? Double == 2)
        #expect(sent["parentId"] as? String == parent.uuidString)
        #expect(sent["tagIds"] as? [String] == [tag.uuidString])
        #expect(sent["entityTypeId"] == nil)
    }

    @Test func patchQuantitySendsOnlyQuantity() async throws {
        let id = UUID()
        _ = try await client().patchEntity(EntityPatch(id: id, quantity: 3))
        let request = try #require(lastRequest)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path() == "/api/v1/entities/\(id.uuidString.lowercased())")
        let sent = try json(body(of: request))
        #expect(Set(sent.keys) == ["id", "quantity"])
        #expect(sent["quantity"] as? Double == 3)
    }

    @Test func updateKeepsUneditedFields() async throws {
        let entity = try decode(Entity.self, "entity-item")
        var update = EntityUpdate(entity: entity)
        update.name = "Perceuse sans fil"
        _ = try await client().updateEntity(update)
        let request = try #require(lastRequest)
        #expect(request.httpMethod == "PUT")
        let sent = try json(body(of: request))
        #expect(sent["name"] as? String == "Perceuse sans fil")
        #expect(sent["serialNumber"] as? String == entity.serialNumber)
        #expect(sent["parentId"] as? String == entity.parent?.id.uuidString)
        #expect(sent["assetId"] as? String == (entity.assetId?.description ?? ""))
        #expect((sent["fields"] as? [Any])?.count == entity.fields.count)
        #expect(sent["purchaseDate"] as? String == (entity.purchaseDate?.description ?? ""))
    }

    @Test func movingClearsLocationOverride() throws {
        var update = EntityUpdate(entity: try decode(Entity.self, "entity-item"))
        update.locationId = UUID()
        let original = update.parentId
        update.move(to: original)
        #expect(update.locationId != nil) // unchanged parent: keep the override
        let newParent = UUID()
        update.move(to: newParent)
        #expect(update.parentId == newParent)
        #expect(update.locationId == nil)
    }

    @Test func uploadAttachmentIsMultipart() async throws {
        let id = UUID()
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE0])
        _ = try await client(201).uploadAttachment(entityID: id, .jpegPhoto(photo, primary: true))
        let request = try #require(lastRequest)
        #expect(request.url?.path() == "/api/v1/entities/\(id.uuidString.lowercased())/attachments")
        let contentType = try #require(request.value(forHTTPHeaderField: "Content-Type"))
        #expect(contentType.hasPrefix("multipart/form-data; boundary="))
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer TOKEN")
        let raw = try #require(body(of: request))
        let text = String(decoding: raw, as: UTF8.self)
        #expect(text.contains("name=\"file\"; filename=\"photo.jpg\""))
        #expect(text.contains("name=\"type\"\r\n\r\nphoto\r\n"))
        #expect(text.contains("name=\"primary\"\r\n\r\ntrue\r\n"))
        #expect(raw.range(of: photo) != nil)
    }
}
