import Foundation
import HomeboxKit
import Observation

/// Form state for creating or editing an item.
@MainActor
@Observable
final class ItemEditorModel {
    enum Mode {
        /// `locationID` preselects a location (e.g. "add here" from a location).
        case create(locationID: UUID?, barcode: String? = nil)
        case edit(Entity)
    }

    struct NewPhoto: Identifiable, Equatable {
        let id = UUID()
        var jpegData: Data
    }

    let mode: Mode
    var name: String
    var quantity: Int
    var locationID: UUID?
    var tagIDs: Set<UUID>
    var description: String
    var newPhotos: [NewPhoto] = []
    var fields: [EditableField] = []

    /// A custom field being edited. `id` is local (stable for SwiftUI lists).
    struct EditableField: Identifiable, Equatable {
        let id = UUID()
        var serverID: UUID?
        var name: String
        var value: CustomFieldValue

        var entityField: EntityField {
            EntityField(id: serverID, name: name.trimmingCharacters(in: .whitespacesAndNewlines), value: value)
        }

        var isValid: Bool {
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.textValue.count <= 500
        }
    }

    private(set) var isSaving = false
    var errorMessage: String?

    private let initialQuantity: Int
    private let lastLocation: LastLocationStore

    init(mode: Mode, lastLocation: LastLocationStore = LastLocationStore(), knownLocationIDs: Set<UUID>? = nil) {
        self.mode = mode
        self.lastLocation = lastLocation
        switch mode {
        case .create(let preset, let barcode):
            name = ""
            quantity = 1
            initialQuantity = 1
            description = barcode.map { String(localized: "Barcode: \($0)") } ?? ""
            tagIDs = []
            // Forget a remembered location that no longer exists.
            let remembered = lastLocation.locationID.flatMap { id in
                (knownLocationIDs?.contains(id) ?? true) ? id : nil
            }
            locationID = preset ?? remembered
        case .edit(let entity):
            name = entity.name
            let shown = max(1, Int(entity.quantity.rounded()))
            quantity = shown
            initialQuantity = shown
            description = entity.description
            tagIDs = Set(entity.tags.map(\.id))
            fields = entity.fields.map { EditableField(serverID: $0.id, name: $0.name, value: $0.value) }
            locationID = (entity.location ?? entity.parent)?.id
        }
    }

    var isNew: Bool {
        if case .create = mode { return true }
        return false
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canSave: Bool {
        !trimmedName.isEmpty && trimmedName.count <= 255 && description.count <= 1000
            && fields.allSatisfy(\.isValid) && !isSaving
    }

    func addField(kind: CustomFieldValue.Kind = .text, today: CalendarDay = CalendarDay(date: .now)) {
        fields.append(EditableField(name: "", value: .empty(kind, today: today)))
    }

    func changeKind(of fieldID: UUID, to kind: CustomFieldValue.Kind, today: CalendarDay = CalendarDay(date: .now)) {
        guard let index = fields.firstIndex(where: { $0.id == fieldID }) else { return }
        fields[index].value = fields[index].value.converted(to: kind, today: today)
    }

    func moveFields(from source: IndexSet, to destination: Int) {
        fields.move(fromOffsets: source, toOffset: destination)
    }

    func deleteFields(at offsets: IndexSet) {
        fields.remove(atOffsets: offsets)
    }

    func addPhoto(jpegData: Data) {
        newPhotos.append(NewPhoto(jpegData: jpegData))
    }

    func removePhoto(_ photo: NewPhoto) {
        newPhotos.removeAll { $0.id == photo.id }
    }

    /// Creates or updates the item, then uploads the new photos as attachments.
    /// Returns the item as the server last sent it.
    func save(api: any InventoryAPI) async throws -> Entity {
        isSaving = true
        defer { isSaving = false }

        var saved: Entity
        let hadPhoto: Bool
        switch mode {
        case .create:
            saved = try await api.createEntity(EntityCreate(
                name: trimmedName,
                quantity: Double(quantity),
                description: description,
                parentId: locationID,
                tagIds: tagIDs.sorted { $0.uuidString < $1.uuidString }
            ))
            hadPhoto = false
            if let locationID { lastLocation.locationID = locationID }
            // EntityCreate has no fields: add them with a PUT on the new item.
            if !fields.isEmpty {
                var update = EntityUpdate(entity: saved)
                update.setFields(fields.map(\.entityField), original: [])
                saved = try await api.updateEntity(update)
            }
        case .edit(let entity):
            var update = EntityUpdate(entity: entity)
            update.name = trimmedName
            update.description = description
            // Keep fractional or zero quantities unless the user changed it.
            if quantity != initialQuantity { update.quantity = Double(quantity) }
            let originalLocation = (entity.location ?? entity.parent)?.id
            if locationID != originalLocation { update.move(to: locationID) }
            update.tagIds = tagIDs.sorted { $0.uuidString < $1.uuidString }
            update.setFields(fields.map(\.entityField), original: entity.fields)
            saved = try await api.updateEntity(update)
            hadPhoto = entity.attachments.contains { $0.type == "photo" && $0.primary }
        }

        var failedUploads = 0
        for (offset, photo) in newPhotos.enumerated() {
            let upload = AttachmentUpload.jpegPhoto(
                photo.jpegData,
                name: "photo-\(offset + 1)",
                primary: !hadPhoto && offset == 0
            )
            do {
                saved = try await api.uploadAttachment(entityID: saved.id, upload)
            } catch {
                failedUploads += 1
            }
        }
        if failedUploads > 0 {
            // The item exists: the caller closes the sheet and reports this.
            throw PartialSaveError(entity: saved, failedUploads: failedUploads)
        }
        return saved
    }
}

/// The item was saved but some photos could not be uploaded.
struct PartialSaveError: LocalizedError {
    let entity: Entity
    let failedUploads: Int

    var errorDescription: String? {
        String(localized: "The item was saved, but \(failedUploads) photo(s) could not be uploaded.")
    }
}
