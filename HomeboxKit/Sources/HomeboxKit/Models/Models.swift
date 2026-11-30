import Foundation

// MARK: - Server status

/// `GET /v1/status` (no authentication required).
public struct APISummary: Codable, Hashable, Sendable {
    public struct Build: Codable, Hashable, Sendable {
        public var version: String
        public var commit: String
        public var buildTime: String
    }

    public struct Latest: Codable, Hashable, Sendable {
        public var version: String
        /// Free-form Go time string (e.g. `2026-10-23 18:27:49 +0000 UTC`), not RFC 3339.
        public var date: String
    }

    public struct OIDCStatus: Codable, Hashable, Sendable {
        public var enabled: Bool
        public var buttonText: String?
        public var allowLocal: Bool?
    }

    public struct TelemetryStatus: Codable, Hashable, Sendable {
        public var enabled: Bool
    }

    public var health: Bool
    public var title: String
    public var message: String
    public var build: Build
    public var latest: Latest?
    public var demo: Bool
    public var allowRegistration: Bool
    public var labelPrinting: Bool?
    public var oidc: OIDCStatus?
    public var telemetry: TelemetryStatus?
    /// Documented as an array, but the server sends `null`.
    public var versions: [String]?
}

// MARK: - Authentication

/// `POST /v1/users/login` body.
public struct LoginForm: Codable, Hashable, Sendable {
    public var username: String
    public var password: String
    public var stayLoggedIn: Bool

    public init(username: String, password: String, stayLoggedIn: Bool = true) {
        self.username = username
        self.password = password
        self.stayLoggedIn = stayLoggedIn
    }
}

/// `POST /v1/users/login` response. `token` includes the `Bearer ` prefix.
public struct TokenResponse: Codable, Hashable, Sendable {
    public var token: String
    public var expiresAt: Date
    public var attachmentToken: String

    /// The token without the `Bearer ` prefix, as it should be stored.
    public var rawToken: String { AuthToken.stripBearer(token) }
}

/// `GET /v1/users/refresh` response. Undocumented in the OpenAPI spec:
/// the field is `raw` (no `Bearer ` prefix), not `token`.
public struct RefreshResponse: Codable, Hashable, Sendable {
    public var raw: String
    public var expiresAt: Date
    public var attachmentToken: String
}

public enum AuthToken {
    public static func stripBearer(_ token: String) -> String {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix("bearer ") {
            return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }
}

// MARK: - Users

/// `GET /v1/users/self` returns `{"item": User}`.
public struct Wrapped<Item: Codable & Sendable & Hashable>: Codable, Hashable, Sendable {
    public var item: Item
}

public struct User: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var email: String
    public var isSuperuser: Bool
    public var defaultGroupId: UUID?
    public var groupIds: [UUID]
    public var oidcIssuer: String?
    public var oidcSubject: String?
}

// MARK: - Entity types and tags

public struct EntityType: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var description: String
    public var isLocation: Bool
    public var icon: String
    public var defaultTemplateId: UUID?
    public var createdAt: Date
    public var updatedAt: Date

    /// Homebox stores an empty string when no icon is set. The fallback keeps
    /// locations and regular items visually distinct in every picker.
    public var displayIcon: String {
        icon.isEmpty ? (isLocation ? "folder" : "shippingbox") : icon
    }
}

public struct Tag: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// `nil` for root tags (the server sends the zero UUID).
    public var parentId: UUID?
    public var name: String
    public var description: String
    public var color: String
    public var icon: String
    public var createdAt: Date
    public var updatedAt: Date
}

// MARK: - Entities

/// An item or a location (Homebox ≥ 0.26 merged both into "entities").
public struct EntitySummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var assetId: AssetID?
    public var name: String
    public var description: String
    public var quantity: Double
    public var insured: Bool
    public var archived: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var purchasePrice: Double
    public var entityType: EntityType?
    public var tags: [Tag]
    public var imageId: UUID?
    public var thumbnailId: UUID?
    public var soldDate: CalendarDay?
    /// Only populated when listing locations.
    public var itemCount: Double?

    private var _parent: Indirect<EntitySummary>?
    public var parent: EntitySummary? { _parent?.value }

    public var isLocation: Bool { entityType?.isLocation ?? false }

    enum CodingKeys: String, CodingKey {
        case id, assetId, name, description, quantity, insured, archived
        case createdAt, updatedAt, purchasePrice, entityType, tags
        case imageId, thumbnailId, soldDate, itemCount
        case _parent = "parent"
    }
}

/// `GET /v1/entities/{id}`.
public struct Entity: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var assetId: AssetID?
    public var name: String
    public var description: String
    public var quantity: Double
    public var insured: Bool
    public var archived: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var entityType: EntityType?
    public var tags: [Tag]
    public var imageId: UUID?
    public var thumbnailId: UUID?

    public var parent: EntitySummary?
    /// Resolved location: own location, else nearest location ancestor.
    public var location: EntitySummary?
    /// Set only when the entity has its own location.
    public var locationId: UUID?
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
    public var attachments: [Attachment]
    public var fields: [EntityField]

    /// Location-only.
    public var children: [EntitySummary]?
    public var totalPrice: Double?

    public var isLocation: Bool { entityType?.isLocation ?? false }
}

public struct Attachment: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var type: String
    public var primary: Bool
    public var path: String
    public var title: String
    public var mimeType: String?
    public var createdAt: Date
    public var updatedAt: Date
}

public struct EntityField: Codable, Hashable, Sendable {
    public var id: UUID?
    public var type: String
    public var name: String
    public var textValue: String
    public var numberValue: Int
    public var booleanValue: Bool

    public init(id: UUID? = nil, type: String, name: String, textValue: String = "", numberValue: Int = 0, booleanValue: Bool = false) {
        self.id = id
        self.type = type
        self.name = name
        self.textValue = textValue
        self.numberValue = numberValue
        self.booleanValue = booleanValue
    }
}

/// `GET /v1/entities`.
public struct EntityListResult: Codable, Hashable, Sendable {
    /// `-1` when the request did not specify a page.
    public var page: Int
    public var pageSize: Int
    public var total: Int
    public var totalPrice: Double?
    public var items: [EntitySummary]

    public init(page: Int, pageSize: Int, total: Int, totalPrice: Double? = nil, items: [EntitySummary]) {
        self.page = page
        self.pageSize = pageSize
        self.total = total
        self.totalPrice = totalPrice
        self.items = items
    }
}

/// `GET /v1/entities/{id}/path`: root first, requested entity last.
public struct EntityPath: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// `location` or `item` (the server currently sends `location` for all).
    public var type: String

    public init(id: UUID, name: String, type: String) {
        self.id = id
        self.name = name
        self.type = type
    }
}

/// `GET /v1/entities/tree`.
public struct TreeItem: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// `location` or `item`.
    public var type: String
    public var children: [TreeItem]

    public init(id: UUID, name: String, type: String, children: [TreeItem] = []) {
        self.id = id
        self.name = name
        self.type = type
        self.children = children
    }
}

// MARK: - Errors

/// Error body, e.g. `{"error": "unauthorized"}`.
public struct APIErrorBody: Codable, Hashable, Sendable {
    public var error: String
    public var fields: String?
}
