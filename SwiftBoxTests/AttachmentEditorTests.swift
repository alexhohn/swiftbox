import Foundation
import HomeboxKit
import Testing
import UIKit
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample

@MainActor
@Suite("Attachments")
struct AttachmentEditorTests {
    private func defaults() -> LastLocationStore {
        LastLocationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    /// The sample drill with two photos (the second one primary) and its documents.
    private func drillWithPhotos(_ api: MockInventoryAPI) async throws -> (Entity, HomeboxKit.Attachment, HomeboxKit.Attachment) {
        let a = HomeboxKit.Attachment.sample(type: "photo", title: "a.jpg", mimeType: "image/jpeg")
        let b = HomeboxKit.Attachment.sample(type: "photo", title: "b.jpg", mimeType: "image/jpeg", primary: true)
        let index = try #require(api.items.firstIndex { $0.id == Sample.drillID })
        api.items[index].attachments += [a, b, .sample(type: "thumbnail", title: "t")]
        return (try await api.entity(id: Sample.drillID), a, b)
    }

    @Test func documentsAreGroupedForTheDetail() async throws {
        let drill = try await MockInventoryAPI().entity(id: Sample.drillID)
        #expect(drill.documentsByKind.map(\.kind) == [.receipt, .manual, .warranty])
    }

    @Test func uploadDocumentsWithTheirType() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.addDocument(data: Data("%PDF".utf8), filename: "Notice.PDF")
        model.addDocument(data: Data([1, 2]), filename: "ticket.heic", kind: .receipt)
        model.newDocuments[0].kind = .manual
        _ = try await model.save(api: api)
        let uploads = api.uploads.map(\.1)
        #expect(uploads.map(\.type) == ["manual", "receipt"])
        #expect(uploads.map(\.mimeType) == ["application/pdf", "image/heic"])
        #expect(uploads.allSatisfy { !$0.primary })
    }

    @Test func deleteNeedsSaveAndHidesTheAttachment() async throws {
        let api = MockInventoryAPI()
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.deleteExisting(Sample.invoiceID)
        #expect(!model.remainingDocuments.flatMap(\.attachments).contains { $0.id == Sample.invoiceID })
        #expect(api.deletedAttachments.isEmpty) // nothing sent before saving
        let saved = try await model.save(api: api)
        #expect(api.deletedAttachments == [Sample.invoiceID])
        #expect(!saved.attachments.contains { $0.id == Sample.invoiceID })
    }

    @Test func choosingTheMainPhoto() async throws {
        let api = MockInventoryAPI()
        let (drill, a, b) = try await drillWithPhotos(api)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        #expect(model.primaryPhotoID == b.id)
        #expect(model.remainingPhotos.map(\.id) == [b.id, a.id]) // thumbnails are not listed
        model.makePrimary(a.id)
        let saved = try await model.save(api: api)
        let update = try #require(api.attachmentUpdates.last)
        #expect(update.0 == a.id && update.1.primary && update.1.type == "photo")
        #expect(saved.photoAttachments.first?.id == a.id)
    }

    @Test func unchangedMainPhotoSendsNothing() async throws {
        let api = MockInventoryAPI()
        let (drill, _, _) = try await drillWithPhotos(api)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.name = "Perceuse"
        _ = try await model.save(api: api)
        #expect(api.attachmentUpdates.isEmpty)
        #expect(api.deletedAttachments.isEmpty)
    }

    @Test func deletingTheMainPhotoPromotesTheNextOne() async throws {
        let api = MockInventoryAPI()
        let (drill, a, b) = try await drillWithPhotos(api)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.deleteExisting(b.id)
        #expect(model.primaryPhotoID == a.id)
        model.addPhoto(jpegData: Data([9]))
        _ = try await model.save(api: api)
        #expect(api.deletedAttachments == [b.id])
        #expect(api.attachmentUpdates.map(\.0) == [a.id])
        #expect(api.uploads.last?.1.primary == false) // a photo is already primary
    }

    @Test func failedUploadsAreReported() async throws {
        let api = MockInventoryAPI()
        api.failUploads = true
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: defaults())
        model.addDocument(data: Data([1]), filename: "x.pdf")
        await #expect(throws: PartialSaveError.self) { _ = try await model.save(api: api) }
    }

    @Test func filesForQuickLook() throws {
        #expect(AttachmentFiles.fileName(title: "Facture", mimeType: "application/pdf") == "Facture.pdf")
        #expect(AttachmentFiles.fileName(title: "notice.pdf", mimeType: "image/jpeg") == "notice.pdf")
        #expect(AttachmentFiles.fileName(title: "a/b", mimeType: nil) == "a-b")
        let url = try AttachmentFiles.write(Data("%PDF".utf8), attachmentID: UUID(), title: "Garantie", mimeType: "application/pdf")
        #expect(url.lastPathComponent == "Garantie.pdf")
        #expect(try Data(contentsOf: url) == Data("%PDF".utf8))
    }

    @Test func scannedPagesBecomeOnePDF() {
        let page = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 140)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 140))
        }
        let pdf = AttachmentFiles.pdf(from: [page, page])
        #expect(pdf.starts(with: Data("%PDF".utf8)))
        let document = CGPDFDocument(CGDataProvider(data: pdf as CFData)!)
        #expect(document?.numberOfPages == 2)
        #expect(AttachmentFiles.scanFileName(date: Date(timeIntervalSince1970: 1_764_000_000)).hasSuffix(".pdf"))
    }
}
