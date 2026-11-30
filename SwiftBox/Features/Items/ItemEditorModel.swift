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
    /// Category of the item (`nil` = no type). Only non-location types are
    /// offered in the editor; locations are chosen in the Location picker.
    var typeID: UUID?
    var description: String
    var newPhotos: [NewPhoto] = []
    var newDocuments: [NewDocument] = []
    /// Existing attachments (edit mode), without server thumbnails.
    let existingAttachments: [Attachment]
    /// Existing attachments to delete when saving.
    private(set) var deletedAttachmentIDs: Set<UUID> = []
    /// Photo to make primary when saving (existing photos only).
    var primaryPhotoID: UUID?
    private let originalPrimaryPhotoID: UUID?

    /// A file to upload as a document (invoice, manual, warranty…).
    struct NewDocument: Identifiable, Equatable {
        let id = UUID()
        var data: Data
        var filename: String
        var mimeType: String
        var kind: AttachmentKind

        var upload: AttachmentUpload {
            .document(data, filename: filename, mimeType: mimeType, kind: kind)
        }
    }
    var fields: [EditableField] = []

    // Purchase and warranty
    var purchasePrice: Double?
    var purchaseFrom = ""
    var purchaseDate: CalendarDay?
    var lifetimeWarranty = false
    var warrantyExpires: CalendarDay?
    var warrantyDetails = ""

    /// True when the purchase / warranty section holds anything.
    var hasPurchaseOrWarranty: Bool {
        (purchasePrice ?? 0) != 0 || !purchaseFrom.isEmpty || purchaseDate != nil
            || lifetimeWarranty || warrantyExpires != nil || !warrantyDetails.isEmpty
    }

    /// Writes the purchase and warranty fields into an update.
    func applyPurchaseAndWarranty(to update: inout EntityUpdate) {
        update.purchasePrice = max(0, purchasePrice ?? 0)
        update.purchaseFrom = purchaseFrom.trimmingCharacters(in: .whitespacesAndNewlines)
        update.purchaseDate = purchaseDate
        update.lifetimeWarranty = lifetimeWarranty
        // A lifetime warranty has no end date.
        update.warrantyExpires = lifetimeWarranty ? nil : warrantyExpires
        update.warrantyDetails = warrantyDetails
    }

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
        if case .edit(let entity) = mode {
            existingAttachments = entity.attachments.filter { $0.kind != nil }
            originalPrimaryPhotoID = entity.photoAttachments.first(where: \.primary)?.id
        } else {
            existingAttachments = []
            originalPrimaryPhotoID = nil
        }
        primaryPhotoID = originalPrimaryPhotoID
        switch mode {
        case .create(let preset, let barcode):
            name = ""
            quantity = 1
            initialQuantity = 1
            description = barcode.map { String(localized: "Barcode: \($0)") } ?? ""
            tagIDs = []
            typeID = nil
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
            typeID = entity.entityType?.id
            fields = entity.fields.map { EditableField(serverID: $0.id, name: $0.name, value: $0.value) }
            purchasePrice = entity.purchasePrice == 0 ? nil : entity.purchasePrice
            purchaseFrom = entity.purchaseFrom
            purchaseDate = entity.purchaseDate
            lifetimeWarranty = entity.lifetimeWarranty
            warrantyExpires = entity.warrantyExpires
            warrantyDetails = entity.warrantyDetails
            locationID = (entity.location ?? entity.parent)?.id
        }
    }

    /// The item being edited, for attachment URLs.
    var entityID: UUID? {
        if case .edit(let entity) = mode { return entity.id }
        return nil
    }

    var isNew: Bool {
        if case .create = mode { return true }
        return false
    }

    /// The scanned EAN when the item was started from a barcode.
    var barcode: String? {
        if case .create(_, let barcode) = mode { return barcode }
        return nil
    }

    /// Fills the draft from a product-database result. Only overwrite fields
    /// the user has not edited yet, so a lookup never destroys their typing.
    func apply(_ product: BarcodeProduct) {
        if trimmedName.isEmpty { name = product.item.name }
        let autoDescription = barcode.map { String(localized: "Barcode: \($0)") }
        if description.isEmpty || description == autoDescription {
            var parts: [String] = []
            if !product.item.description.isEmpty { parts.append(product.item.description) }
            if let maker = product.manufacturer, !maker.isEmpty { parts.append(maker) }
            if let modelNumber = product.modelNumber, !modelNumber.isEmpty { parts.append(modelNumber) }
            description = parts.joined(separator: " · ")
        }
        if product.item.quantity > 1 { quantity = max(1, Int(product.item.quantity.rounded())) }
        tagIDs.formUnion(product.item.tagIds)
        if typeID == nil { typeID = product.item.entityTypeId }
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The text field accepts digits only; the stepper already enforced this
    /// range before the keypad was added.
    var quantityIsValid: Bool { (1...1_000_000).contains(quantity) }

    var canSave: Bool {
        !trimmedName.isEmpty && trimmedName.count <= 255 && description.count <= 1000
            && fields.allSatisfy(\.isValid) && (purchasePrice ?? 0) >= 0
            && purchaseFrom.count <= 255 && quantityIsValid && !isSaving
    }

    func addField(
        kind: CustomFieldValue.Kind = .text,
        today: CalendarDay = CalendarDay(date: .now),
        name: String = ""
    ) {
        fields.append(EditableField(name: name, value: .empty(kind, today: today)))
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

    var remainingPhotos: [Attachment] {
        existingAttachments.filter { $0.kind == .photo && !deletedAttachmentIDs.contains($0.id) }
            .sorted { ($0.id == primaryPhotoID) && ($1.id != primaryPhotoID) }
    }

    /// Existing documents still kept, grouped by kind.
    var remainingDocuments: [(kind: AttachmentKind, attachments: [Attachment])] {
        AttachmentKind.documents.compactMap { kind in
            let matching = existingAttachments.filter { $0.kind == kind && !deletedAttachmentIDs.contains($0.id) }
            return matching.isEmpty ? nil : (kind, matching)
        }
    }

    func addDocument(data: Data, filename: String, mimeType: String? = nil, kind: AttachmentKind = .attachment) {
        let ext = (filename as NSString).pathExtension
        newDocuments.append(NewDocument(
            data: data,
            filename: filename,
            mimeType: mimeType ?? AttachmentUpload.mimeType(forExtension: ext),
            kind: kind
        ))
    }

    func removeDocument(_ document: NewDocument) {
        newDocuments.removeAll { $0.id == document.id }
    }

    /// Marks an existing attachment for deletion. Deleting the primary
    /// photo promotes the next remaining photo.
    func deleteExisting(_ attachmentID: UUID) {
        deletedAttachmentIDs.insert(attachmentID)
        if primaryPhotoID == attachmentID {
            primaryPhotoID = remainingPhotos.first?.id
        }
    }

    func makePrimary(_ attachmentID: UUID) {
        guard remainingPhotos.contains(where: { $0.id == attachmentID }) else { return }
        primaryPhotoID = attachmentID
    }

    /// Creates or updates the item, applies attachment changes (deletions,
    /// primary photo) and uploads the new photos and documents.
    /// Returns the item as the server last sent it.
    func save(api: any InventoryAPI) async throws -> Entity {
        isSaving = true
        defer { isSaving = false }

        var saved: Entity
        switch mode {
        case .create:
            saved = try await api.createEntity(EntityCreate(
                name: trimmedName,
                quantity: Double(quantity),
                description: description,
                parentId: locationID,
                entityTypeId: typeID,
                tagIds: tagIDs.sorted { $0.uuidString < $1.uuidString }
            ))
            if let locationID { lastLocation.locationID = locationID }
            // EntityCreate has no custom fields, purchase or warranty: add
            // them with a PUT on the new item.
            if !fields.isEmpty || hasPurchaseOrWarranty {
                var update = EntityUpdate(entity: saved)
                update.setFields(fields.map(\.entityField), original: [])
                applyPurchaseAndWarranty(to: &update)
                saved = try await api.updateEntity(update)
            }
        case .edit(let entity):
            var update = EntityUpdate(entity: entity)
            update.name = trimmedName
            update.description = description
            update.entityTypeId = typeID
            // Keep fractional or zero quantities unless the user changed it.
            if quantity != initialQuantity { update.quantity = Double(quantity) }
            let originalLocation = (entity.location ?? entity.parent)?.id
            if locationID != originalLocation { update.move(to: locationID) }
            update.tagIds = tagIDs.sorted { $0.uuidString < $1.uuidString }
            update.setFields(fields.map(\.entityField), original: entity.fields)
            applyPurchaseAndWarranty(to: &update)
            saved = try await api.updateEntity(update)
        }

        var failedUploads = 0

        // Existing attachments: deletions, then the primary photo.
        for attachmentID in deletedAttachmentIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            do {
                try await api.deleteAttachment(entityID: saved.id, attachmentID: attachmentID)
                saved.attachments.removeAll { $0.id == attachmentID } // DELETE returns no entity
            } catch {
                failedUploads += 1
            }
        }
        let keptPhotoPrimary = primaryPhotoID.flatMap { id in remainingPhotos.first { $0.id == id } }
        if let photo = keptPhotoPrimary, photo.id != originalPrimaryPhotoID {
            var update = AttachmentUpdate(attachment: photo)
            update.primary = true
            do {
                saved = try await api.updateAttachment(entityID: saved.id, attachmentID: photo.id, update)
            } catch {
                failedUploads += 1
            }
        }
        let hasPrimaryPhoto = keptPhotoPrimary != nil

        for (offset, photo) in newPhotos.enumerated() {
            let upload = AttachmentUpload.jpegPhoto(
                photo.jpegData,
                name: "photo-\(offset + 1)",
                primary: !hasPrimaryPhoto && offset == 0
            )
            do {
                saved = try await api.uploadAttachment(entityID: saved.id, upload)
            } catch {
                failedUploads += 1
            }
        }
        for document in newDocuments {
            do {
                saved = try await api.uploadAttachment(entityID: saved.id, document.upload)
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

/// The item was saved but some files could not be uploaded or deleted.
struct PartialSaveError: LocalizedError {
    let entity: Entity
    let failedUploads: Int

    var errorDescription: String? {
        String(localized: "The item was saved, but \(failedUploads) file(s) could not be sent or deleted.")
    }
}
