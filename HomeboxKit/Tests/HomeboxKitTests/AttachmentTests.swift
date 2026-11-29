import Foundation
import Testing
@testable import HomeboxKit

private func attachment(_ type: String, primary: Bool = false, title: String = "f", mime: String? = nil) throws -> HomeboxKit.Attachment {
    var json: [String: Any] = [
        "id": UUID().uuidString, "type": type, "primary": primary, "path": "", "title": title,
        "createdAt": "2026-11-29T14:55:54.90907+01:00", "updatedAt": "2026-11-29T14:55:54.90907+01:00",
    ]
    if let mime { json["mimeType"] = mime }
    return try HomeboxCoding.makeDecoder().decode(HomeboxKit.Attachment.self, from: JSONSerialization.data(withJSONObject: json))
}

@Suite("Attachments")
struct AttachmentModelTests {
    @Test func groupingAndPhotos() throws {
        var entity = try decode(Entity.self, "entity-item")
        let photo = try attachment("photo")
        let primary = try attachment("photo", primary: true)
        let receipt = try attachment("receipt", title: "facture.pdf")
        let manual = try attachment("manual", mime: "application/pdf")
        entity.attachments = [photo, receipt, try attachment("thumbnail"), primary, manual]
        #expect(entity.photoAttachments.map(\.id) == [primary.id, photo.id])
        #expect(entity.documentsByKind.map(\.kind) == [.receipt, .manual])
        #expect(receipt.isPDF && manual.isPDF && !photo.isPDF)
        #expect(try attachment("thumbnail").kind == nil)
    }

    @Test func mimeTypes() {
        #expect(AttachmentUpload.mimeType(forExtension: "PDF") == "application/pdf")
        #expect(AttachmentUpload.mimeType(forExtension: "heic") == "image/heic")
        #expect(AttachmentUpload.mimeType(forExtension: "zip") == "application/octet-stream")
    }
}

extension APIClientTests {
    private func attachmentClient(status: Int = 200, body: Data, contentType: String = "application/json") -> APIClient {
        let session = MockURLProtocol.session { _ in .init(status: status, contentType: contentType, body: body) }
        return APIClient(serverURL: server, session: session) { "T" }
    }

    private var lastAttachmentRequest: URLRequest? { MockURLProtocol.lock.withLock { MockURLProtocol.requests.last } }

    @Test func documentUploadCarriesKind() async throws {
        let id = UUID()
        _ = try await attachmentClient(status: 201, body: try fixture("entity-item"))
            .uploadAttachment(entityID: id, .document(Data("%PDF".utf8), filename: "facture.pdf", mimeType: "application/pdf", kind: .receipt))
        let request = try #require(lastAttachmentRequest)
        let raw = try #require(body(of: request))
        let text = String(decoding: raw, as: UTF8.self)
        #expect(text.contains("name=\"type\"\r\n\r\nreceipt\r\n"))
        #expect(text.contains("filename=\"facture.pdf\""))
        #expect(text.contains("Content-Type: application/pdf"))
        #expect(text.contains("name=\"primary\"\r\n\r\nfalse\r\n"))
    }

    @Test func makePhotoPrimary() async throws {
        let entityID = UUID()
        var update = AttachmentUpdate(attachment: try attachment("photo"))
        update.primary = true
        let attachmentID = UUID()
        _ = try await attachmentClient(body: try fixture("entity-item")).updateAttachment(entityID: entityID, attachmentID: attachmentID, update)
        let request = try #require(lastAttachmentRequest)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path() == "/api/v1/entities/\(entityID.uuidString.lowercased())/attachments/\(attachmentID.uuidString.lowercased())")
        let raw = try #require(body(of: request))
        let sent = try #require(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        #expect(sent["primary"] as? Bool == true)
        #expect(sent["type"] as? String == "photo")
    }

    @Test func deleteAndDownload() async throws {
        let entityID = UUID(), attachmentID = UUID()
        try await attachmentClient(status: 204, body: Data()).deleteAttachment(entityID: entityID, attachmentID: attachmentID)
        #expect(lastAttachmentRequest?.httpMethod == "DELETE")

        let pdf = Data("%PDF-1.7".utf8)
        let file = try await attachmentClient(body: pdf, contentType: "application/pdf").downloadAttachment(entityID: entityID, attachmentID: attachmentID)
        #expect(file.data == pdf)
        #expect(file.mimeType == "application/pdf")
        #expect(lastAttachmentRequest?.value(forHTTPHeaderField: "Authorization") == "Bearer T")

        await #expect(throws: HomeboxError.server(status: 404, message: "not found")) {
            _ = try await attachmentClient(status: 404, body: Data(#"{"error":"not found"}"#.utf8)).downloadAttachment(entityID: entityID, attachmentID: attachmentID)
        }
    }
}
