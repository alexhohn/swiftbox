import Foundation
import HomeboxKit
import Observation
import UIKit

/// "Add from Photos": photos → suggested items → reviewed items in Homebox.
@MainActor
@Observable
final class PhotoIntakeModel {
    struct Photo: Identifiable, Equatable {
        let id = UUID()
        /// Upright JPEG, sent to Homebox as the item photo.
        let jpegData: Data
    }

    /// A suggestion the user can edit, keep or leave out.
    struct Row: Identifiable, Equatable {
        let id = UUID()
        var isIncluded = true
        var name: String
        var quantity: Int
        var description: String
        var typeID: UUID?
        var photoIndex: Int
    }

    enum Phase: Equatable {
        case choosingPhotos
        case analyzing
        case reviewing
    }

    private(set) var photos: [Photo] = []
    var locationID: UUID?
    var rows: [Row] = []
    /// Attach the photo that shows each item as its main photo.
    var attachPhotos = true
    private(set) var phase: Phase = .choosingPhotos
    private(set) var isSaving = false
    var errorMessage: String?
    /// What the last analysis sent and got back, for debugging on a device.
    private(set) var diagnostics: PhotoIntakeDiagnostics?

    private let lastLocation: LastLocationStore

    init(locationID: UUID?, lastLocation: LastLocationStore = LastLocationStore()) {
        self.lastLocation = lastLocation
        self.locationID = locationID ?? lastLocation.locationID
    }

    var canAddPhotos: Bool { photos.count < PhotoIntake.maxPhotos }
    var canAnalyze: Bool { !photos.isEmpty && phase != .analyzing }
    var includedRows: [Row] { rows.filter { $0.isIncluded && !$0.trimmedName.isEmpty } }

    func addPhoto(_ image: UIImage) {
        guard canAddPhotos, let jpeg = ImageProcessing.jpegData(from: image) else { return }
        photos.append(Photo(jpegData: jpeg))
    }

    func removePhoto(_ photo: Photo) {
        photos.removeAll { $0.id == photo.id }
    }

    /// Back to the photos, keeping them.
    func startOver() {
        rows = []
        phase = .choosingPhotos
        errorMessage = nil
    }

    func analyze(with analyzer: any PhotoIntakeAnalyzer, itemTypes: [EntityType], outputLanguage: String = PhotoIntake.outputLanguage) async {
        let images = photos.compactMap { photo in
            UIImage(data: photo.jpegData)
                .flatMap { ImageProcessing.resized($0, maxDimension: PhotoIntake.analysisDimension) }?
                .cgImage
        }
        guard !images.isEmpty else { return }
        phase = .analyzing
        errorMessage = nil
        var report = PhotoIntakeDiagnostics(
            analyzer: String(describing: type(of: analyzer)),
            availability: String(describing: PhotoIntake.availability),
            outputLanguage: outputLanguage,
            photoSizes: images.map { "\($0.width)×\($0.height)" }
        )
        let start = ContinuousClock.now
        defer {
            report.duration = ContinuousClock.now - start
            diagnostics = report
            PhotoIntake.log.info("Analysis finished in \(report.duration.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))), privacy: .public): \(report.rawItems.count) returned, \(report.keptCount) kept")
        }
        do {
            let suggestions = try await analyzer.suggestItems(in: images, outputLanguage: outputLanguage)
            report.rawItems = suggestions
            let cleaned = PhotoIntake.cleaned(suggestions, photoCount: images.count)
            report.keptCount = cleaned.count
            rows = cleaned.map { item in
                Row(
                    name: item.name,
                    quantity: item.quantity,
                    description: item.description,
                    typeID: Self.matchType(category: item.category, in: itemTypes),
                    photoIndex: item.photoIndex
                )
            }
            phase = .reviewing
            if rows.isEmpty {
                errorMessage = String(localized: "No objects were recognized. Try a closer, brighter photo.")
            }
        } catch {
            phase = .choosingPhotos
            errorMessage = (error as? LocalizedError)?.errorDescription ?? PhotoIntakeError.failed.errorDescription
            report.error = (error as? PhotoIntakeAnalysisError)?.underlying ?? String(describing: error)
        }
    }

    /// The item type whose name matches the category, ignoring case and
    /// accents: the same name first, then one containing the other.
    /// `nil` lets Homebox use its default item type.
    static func matchType(category: String, in types: [EntityType]) -> UUID? {
        let itemTypes = types.filter { !$0.isLocation }
        let key = fold(category)
        guard !key.isEmpty else { return nil }
        if let exact = itemTypes.first(where: { fold($0.name) == key }) { return exact.id }
        return itemTypes.first { type in
            let name = fold(type.name)
            return !name.isEmpty && (name.contains(key) || key.contains(name))
        }?.id
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    struct SaveResult: Equatable {
        var created: Int
        var failedPhotos: Int
    }

    /// Creates the kept items one by one. Stops at the first item Homebox
    /// refuses; a photo that fails to upload does not stop the others.
    func save(api: any InventoryAPI) async throws -> SaveResult {
        isSaving = true
        defer { isSaving = false }
        var result = SaveResult(created: 0, failedPhotos: 0)
        // `rows` must not change while the review list is on screen: its
        // toggles are bound to the rows, and SwiftUI crashed reading a row
        // that had been removed (TestFlight 1.1.0 (13)).
        var createdIDs: Set<Row.ID> = []
        for row in includedRows {
            let entity: Entity
            do {
                entity = try await api.createEntity(EntityCreate(
                    name: row.trimmedName,
                    quantity: Double(row.quantity),
                    description: row.description,
                    parentId: locationID,
                    entityTypeId: row.typeID
                ))
            } catch {
                if result.created == 0 { throw error }
                // Leave only the items not created yet, in one change.
                rows = rows.filter { !createdIDs.contains($0.id) }
                throw PhotoIntakeSaveError(result: result, underlying: error)
            }
            result.created += 1
            createdIDs.insert(row.id)
            if attachPhotos, photos.indices.contains(row.photoIndex) {
                let upload = AttachmentUpload.jpegPhoto(photos[row.photoIndex].jpegData, name: "photo", primary: true)
                do {
                    _ = try await api.uploadAttachment(entityID: entity.id, upload)
                } catch {
                    result.failedPhotos += 1
                }
            }
        }
        if let locationID, result.created > 0 { lastLocation.locationID = locationID }
        return result
    }
}

extension PhotoIntakeModel.Row {
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Some items were created before Homebox refused one: the rows left in the
/// model are the ones not created yet.
struct PhotoIntakeSaveError: LocalizedError {
    let result: PhotoIntakeModel.SaveResult
    let underlying: Error

    var errorDescription: String? {
        String(localized: "\(result.created) item(s) were added, then Homebox refused the next one. The remaining items are still listed.")
    }
}

/// The last analysis, as plain English text to copy into a bug report.
/// Item names appear here (not in the system log): the user chooses to share them.
struct PhotoIntakeDiagnostics: Equatable {
    var date = Date.now
    var analyzer: String
    var availability: String
    var outputLanguage: String
    var photoSizes: [String]
    var duration: Duration = .zero
    var rawItems: [SuggestedItem] = []
    var keptCount = 0
    var error: String?

    var report: String {
        let device = UIDevice.current
        var lines = [
            "SwiftBox \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))",
            "\(device.systemName) \(device.systemVersion), \(Self.modelIdentifier)",
            "Date: \(date.formatted(.iso8601))",
            "Analyzer: \(analyzer), availability: \(availability), language: \(outputLanguage)",
            "Photos: \(photoSizes.count) [\(photoSizes.joined(separator: ", "))]",
            "Duration: \(duration.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))",
            "Items: \(rawItems.count) returned, \(keptCount) kept",
        ]
        if let error { lines.append("Error: \(error)") }
        for item in rawItems {
            lines.append("- \(item.quantity) × \(item.name) | \(item.category) | photo \(item.photoIndex + 1) | \(item.description)")
        }
        return lines.joined(separator: "\n")
    }

    /// "iPhone17,1" rather than the marketing name, like crash reports.
    private static var modelIdentifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
