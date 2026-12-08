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
        do {
            let suggestions = try await analyzer.suggestItems(in: images, outputLanguage: outputLanguage)
            rows = PhotoIntake.cleaned(suggestions, photoCount: images.count).map { item in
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
                throw PhotoIntakeSaveError(result: result, underlying: error)
            }
            result.created += 1
            rows.removeAll { $0.id == row.id }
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
