import Foundation

// Request bodies for the write endpoints. Optional UUIDs are omitted from the
// JSON when `nil`: the server treats a missing key as "not set" (uuid.Nil).

/// `POST /v1/entities` body (`repo.EntityCreate`). Returns an `Entity`.
public struct EntityCreate: Codable, Hashable, Sendable {
    public var name: String
    public var quantity: Double
    public var description: String
    /// Location (or containing item). `nil` creates a root entity.
    public var parentId: UUID?
    /// `nil` lets the server pick the group's default item type.
    public var entityTypeId: UUID?
    public var tagIds: [UUID]

    public init(
        name: String,
        quantity: Double = 1,
        description: String = "",
        parentId: UUID? = nil,
        entityTypeId: UUID? = nil,
        tagIds: [UUID] = []
    ) {
        self.name = name
        self.quantity = quantity
        self.description = description
        self.parentId = parentId
        self.entityTypeId = entityTypeId
        self.tagIds = tagIds
    }
}

/// `PATCH /v1/entities/{id}` body (`repo.EntityPatch`): only the fields that
/// are set change. `tagIds == nil` leaves tags untouched.
public struct EntityPatch: Codable, Hashable, Sendable {
    public var id: UUID
    public var quantity: Double?
    public var parentId: UUID?
    public var tagIds: [UUID]?

    public init(id: UUID, quantity: Double? = nil, parentId: UUID? = nil, tagIds: [UUID]? = nil) {
        self.id = id
        self.quantity = quantity
        self.parentId = parentId
        self.tagIds = tagIds
    }
}

/// `PUT /v1/entities/{id}` body (`repo.EntityUpdate`). The server replaces
/// every field, custom fields included, so start from `init(entity:)` and
/// change only what the user edited.
public struct EntityUpdate: Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var description: String
    public var quantity: Double
    public var assetId: AssetID?
    public var parentId: UUID?
    public var locationId: UUID?
    public var entityTypeId: UUID?
    public var tagIds: [UUID]
    public var fields: [EntityField]
    public var insured: Bool
    public var archived: Bool
    public var syncChildEntityLocations: Bool

    public var serialNumber: String
    public var modelNumber: String
    public var manufacturer: String

    public var lifetimeWarranty: Bool
    public var warrantyExpires: CalendarDay?
    public var warrantyDetails: String

    public var purchasePrice: Double
    public var purchaseDate: CalendarDay?
    public var purchaseFrom: String

    public var soldDate: CalendarDay?
    public var soldTo: String
    public var soldPrice: Double
    public var soldNotes: String

    public var notes: String

    public init(entity: Entity) {
        id = entity.id
        name = entity.name
        description = entity.description
        quantity = entity.quantity
        assetId = entity.assetId
        parentId = entity.parent?.id
        locationId = entity.locationId
        entityTypeId = entity.entityType?.id
        tagIds = entity.tags.map(\.id)
        fields = entity.fields
        insured = entity.insured
        archived = entity.archived
        syncChildEntityLocations = entity.syncChildEntityLocations
        serialNumber = entity.serialNumber
        modelNumber = entity.modelNumber
        manufacturer = entity.manufacturer
        lifetimeWarranty = entity.lifetimeWarranty
        warrantyExpires = entity.warrantyExpires
        warrantyDetails = entity.warrantyDetails
        purchasePrice = entity.purchasePrice
        purchaseDate = entity.purchaseDate
        purchaseFrom = entity.purchaseFrom
        soldDate = entity.soldDate
        soldTo = entity.soldTo
        soldPrice = entity.soldPrice
        soldNotes = entity.soldNotes
        notes = entity.notes
    }

    /// Moves the entity directly under `newParent` (a location), dropping any
    /// location override that only made sense under the previous parent.
    public mutating func move(to newParent: UUID?) {
        guard newParent != parentId else { return }
        parentId = newParent
        locationId = nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(description, forKey: .description)
        try c.encode(quantity, forKey: .quantity)
        // The server expects "" rather than null for an unset asset ID and dates.
        try c.encode(assetId?.description ?? "", forKey: .assetId)
        try c.encodeIfPresent(parentId, forKey: .parentId)
        try c.encodeIfPresent(locationId, forKey: .locationId)
        try c.encodeIfPresent(entityTypeId, forKey: .entityTypeId)
        try c.encode(tagIds, forKey: .tagIds)
        try c.encode(fields, forKey: .fields)
        try c.encode(insured, forKey: .insured)
        try c.encode(archived, forKey: .archived)
        try c.encode(syncChildEntityLocations, forKey: .syncChildEntityLocations)
        try c.encode(serialNumber, forKey: .serialNumber)
        try c.encode(modelNumber, forKey: .modelNumber)
        try c.encode(manufacturer, forKey: .manufacturer)
        try c.encode(lifetimeWarranty, forKey: .lifetimeWarranty)
        try c.encode(warrantyExpires?.description ?? "", forKey: .warrantyExpires)
        try c.encode(warrantyDetails, forKey: .warrantyDetails)
        try c.encode(purchasePrice, forKey: .purchasePrice)
        try c.encode(purchaseDate?.description ?? "", forKey: .purchaseDate)
        try c.encode(purchaseFrom, forKey: .purchaseFrom)
        try c.encode(soldDate?.description ?? "", forKey: .soldDate)
        try c.encode(soldTo, forKey: .soldTo)
        try c.encode(soldPrice, forKey: .soldPrice)
        try c.encode(soldNotes, forKey: .soldNotes)
        try c.encode(notes, forKey: .notes)
    }
}

/// `POST /v1/entities/{id}/duplicate` body (`repo.DuplicateOptions`).
/// All keys are sent explicitly so the Swift defaults, not the server's,
/// decide what is copied.
public struct DuplicateOptions: Codable, Hashable, Sendable {
    public var copyMaintenance: Bool
    public var copyAttachments: Bool
    public var copyCustomFields: Bool
    public var copyPrefix: String

    public init(
        copyMaintenance: Bool = false,
        copyAttachments: Bool = true,
        copyCustomFields: Bool = true,
        copyPrefix: String = "Copy of "
    ) {
        self.copyMaintenance = copyMaintenance
        self.copyAttachments = copyAttachments
        self.copyCustomFields = copyCustomFields
        self.copyPrefix = copyPrefix
    }
}

/// A file to upload as an entity attachment.
public struct AttachmentUpload: Sendable {
    public var data: Data
    public var filename: String
    public var mimeType: String
    /// `photo`, `manual`, `warranty`, `attachment`, `receipt`… `nil` lets the
    /// server infer it from the file extension.
    public var type: String?
    public var primary: Bool

    public init(data: Data, filename: String, mimeType: String, type: String? = nil, primary: Bool = false) {
        self.data = data
        self.filename = filename
        self.mimeType = mimeType
        self.type = type
        self.primary = primary
    }

    public static func jpegPhoto(_ data: Data, name: String = "photo", primary: Bool = false) -> AttachmentUpload {
        AttachmentUpload(data: data, filename: "\(name).jpg", mimeType: "image/jpeg", type: "photo", primary: primary)
    }

    /// `multipart/form-data` body with the `file`, `name`, `type` and
    /// `primary` fields expected by `POST /v1/entities/{id}/attachments`.
    public func multipartBody(boundary: String) -> Data {
        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        func field(_ name: String, _ value: String) {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            append("\(value)\r\n")
        }
        let safeName = filename.replacingOccurrences(of: "\"", with: "")
        field("name", safeName)
        if let type { field("type", type) }
        field("primary", primary ? "true" : "false")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        append("\r\n--\(boundary)--\r\n")
        return body
    }
}

/// `POST /v1/tags` body (`repo.TagCreate`).
public struct TagCreate: Codable, Hashable, Sendable {
    public var name: String
    public var description: String
    /// `#RRGGBB`, or `""` for no color.
    public var color: String
    public var icon: String
    public var parentId: UUID?

    public init(name: String, description: String = "", color: String = "", icon: String = "", parentId: UUID? = nil) {
        self.name = name
        self.description = description
        self.color = color
        self.icon = icon
        self.parentId = parentId
    }
}

/// `PUT /v1/tags/{id}` body (`repo.TagUpdate`): every field is replaced, so
/// start from `init(tag:)` to keep the parent, icon and description.
public struct TagUpdate: Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var description: String
    public var color: String
    public var icon: String
    public var parentId: UUID?

    public init(tag: Tag) {
        id = tag.id
        name = tag.name
        description = tag.description
        color = tag.color
        icon = tag.icon
        parentId = tag.parentId
    }
}
