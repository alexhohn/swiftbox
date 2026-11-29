import HomeboxKit
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

extension AttachmentKind {
    var title: LocalizedStringKey {
        switch self {
        case .photo: "Photo"
        case .manual: "Manual"
        case .receipt: "Receipt"
        case .warranty: "Warranty"
        case .attachment: "Other Document"
        }
    }

    var pluralTitle: LocalizedStringKey {
        switch self {
        case .photo: "Photos"
        case .manual: "Manuals"
        case .receipt: "Receipts"
        case .warranty: "Warranties"
        case .attachment: "Other Documents"
        }
    }

    var systemImage: String {
        switch self {
        case .photo: "photo"
        case .manual: "book.closed"
        case .receipt: "doc.text"
        case .warranty: "checkmark.seal"
        case .attachment: "paperclip"
        }
    }
}

/// Downloaded attachments, cached in the temporary directory so QuickLook
/// can open them with their real name and extension.
enum AttachmentFiles {
    static func fileName(title: String, mimeType: String?) -> String {
        var name = title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "document" }
        if (name as NSString).pathExtension.isEmpty,
           let mimeType, let ext = UTType(mimeType: mimeType.components(separatedBy: ";")[0])?.preferredFilenameExtension {
            name += "." + ext
        }
        return name
    }

    static func write(_ data: Data, attachmentID: UUID, title: String, mimeType: String?) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "SwiftBoxAttachments", directoryHint: .isDirectory)
            .appending(path: attachmentID.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: fileName(title: title, mimeType: mimeType))
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Renders scanned pages as one PDF.
    static func pdf(from pages: [UIImage]) -> Data {
        let bounds = CGRect(origin: .zero, size: pages.first?.size ?? CGSize(width: 612, height: 792))
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for page in pages {
                context.beginPage(withBounds: CGRect(origin: .zero, size: page.size), pageInfo: [:])
                page.draw(in: CGRect(origin: .zero, size: page.size))
            }
        }
    }

    static func scanFileName(date: Date = .now) -> String {
        "Scan \(date.formatted(.iso8601.year().month().day())).pdf"
    }
}

/// `VNDocumentCameraViewController`: scanned pages are returned as images.
struct DocumentScanner: UIViewControllerRepresentable {
    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    var onScan: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, @MainActor VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner
        init(_ parent: DocumentScanner) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<scan.pageCount).map(scan.imageOfPage(at:))
            parent.onScan(pages)
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.dismiss()
        }
    }
}

/// A row for an attachment: icon, title and an optional trailing view.
struct AttachmentRow: View {
    let title: String
    let kind: AttachmentKind
    var isPDF = false
    var isLoading = false
    /// Shows the type under the title (lists that are not grouped by type).
    var showsKind = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isPDF ? "doc.richtext" : kind.systemImage)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                if showsKind {
                    Text(kind.title).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isLoading { ProgressView() }
        }
    }
}
