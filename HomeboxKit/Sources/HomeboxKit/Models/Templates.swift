import Foundation

/// `GET /v1/templates`: a template in the current collection.
public struct EntityTemplateSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var description: String
    public var createdAt: Date
    public var updatedAt: Date
}

/// A custom field carried by a template.
public struct TemplateField: Codable, Hashable, Sendable {
    public var id: UUID?
    public var type: String
    public var name: String
    public var textValue: String
    public var numberValue: Int?
    public var booleanValue: Bool?
    public var timeValue: String?

    public init(
        id: UUID? = nil,
        type: String,
        name: String,
        textValue: String = "",
        numberValue: Int? = nil,
        booleanValue: Bool? = nil,
        timeValue: String? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.textValue = textValue
        self.numberValue = numberValue
        self.booleanValue = booleanValue
        self.timeValue = timeValue
    }
}

public struct TemplateLocationSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
}

public struct TemplateTagSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
}

/// `GET /v1/templates/{id}`: full template, including its defaults.
public struct EntityTemplate: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var description: String
    public var notes: String
    public var defaultName: String?
    public var defaultDescription: String?
    public var defaultManufacturer: String?
    public var defaultModelNumber: String?
    public var defaultQuantity: Double?
    public var defaultLocation: TemplateLocationSummary?
    public var defaultTags: [TemplateTagSummary]
    public var defaultWarrantyDetails: String?
    public var defaultInsured: Bool
    public var defaultLifetimeWarranty: Bool
    public var fields: [TemplateField]
    public var includePurchaseFields: Bool
    public var includeSoldFields: Bool
    public var includeWarrantyFields: Bool
    public var createdAt: Date
    public var updatedAt: Date
}

/// Values used when creating an item from a template. The name is required by
/// the server even when the template defines a default name. `parentId` is the
/// containing location: the server rejects a missing or unknown one.
public struct TemplateItemCreation: Codable, Hashable, Sendable {
    public var name: String
    public var parentId: UUID
    public var description: String?
    public var quantity: Double?
    public var locationId: UUID?
    public var tagIds: [UUID]
    public var entityTypeId: UUID?

    public init(
        name: String,
        parentId: UUID,
        description: String? = nil,
        quantity: Double? = nil,
        locationId: UUID? = nil,
        tagIds: [UUID] = [],
        entityTypeId: UUID? = nil
    ) {
        self.name = name
        self.parentId = parentId
        self.description = description
        self.quantity = quantity
        self.locationId = locationId
        self.tagIds = tagIds
        self.entityTypeId = entityTypeId
    }
}
