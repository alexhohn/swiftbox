import Foundation

// MARK: Entity types

/// `POST /v1/entity-types`.
public struct EntityTypeCreate: Codable, Hashable, Sendable {
    public var name: String
    public var isLocation: Bool
    public var icon: String
    public var defaultTemplateId: UUID?

    public init(name: String, isLocation: Bool = false, icon: String = "", defaultTemplateId: UUID? = nil) {
        self.name = name
        self.isLocation = isLocation
        self.icon = icon
        self.defaultTemplateId = defaultTemplateId
    }
}

/// `PUT /v1/entity-types/{id}`.
public struct EntityTypeUpdate: Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isLocation: Bool
    public var icon: String
    public var defaultTemplateId: UUID?

    public init(id: UUID, name: String, isLocation: Bool, icon: String, defaultTemplateId: UUID? = nil) {
        self.id = id
        self.name = name
        self.isLocation = isLocation
        self.icon = icon
        self.defaultTemplateId = defaultTemplateId
    }

    public init(id: UUID, type: EntityType) {
        self.id = id
        name = type.name
        isLocation = type.isLocation
        icon = type.icon
        defaultTemplateId = type.defaultTemplateId
    }
}

// MARK: Notifiers

/// `GET /v1/notifiers`: a webhook configured on the server.
public struct Notifier: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var url: String
    public var isActive: Bool
    public var groupId: UUID?
    public var userId: UUID?
    public var createdAt: Date
    public var updatedAt: Date
}

public struct NotifierCreate: Codable, Hashable, Sendable {
    public var name: String
    public var url: String
    public var isActive: Bool

    public init(name: String, url: String, isActive: Bool = true) {
        self.name = name
        self.url = url
        self.isActive = isActive
    }
}

public struct NotifierUpdate: Codable, Hashable, Sendable {
    public var name: String
    public var url: String
    public var isActive: Bool

    public init(name: String, url: String, isActive: Bool) {
        self.name = name
        self.url = url
        self.isActive = isActive
    }

    public init(notifier: Notifier) {
        name = notifier.name
        url = notifier.url
        isActive = notifier.isActive
    }
}

/// Homebox validates notifier URLs with shoutrrr: a bare `https://…` address is
/// rejected with 422 because the scheme must name a shoutrrr service. Plain
/// webhooks are stored as `generic+https://…`, the form the server expects for
/// an arbitrary HTTP destination (webhook.site, Home Assistant, …).
public enum NotifierURL {
    public static func normalized(_ raw: String) -> String {
        let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = url.split(separator: ":", maxSplits: 1).first else { return url }
        let isPlainHTTP = scheme.caseInsensitiveCompare("http") == .orderedSame
            || scheme.caseInsensitiveCompare("https") == .orderedSame
        return isPlainHTTP ? "generic+" + url : url
    }
}

// MARK: Collection exports

/// A tracked server export or import job (`/v1/group/exports`).
public struct CollectionExport: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: String
    public var status: String
    public var progress: Int
    public var sizeBytes: Int?
    public var error: String?
    public var artifactPath: String?
    public var groupId: UUID?
    public var createdAt: Date
    public var updatedAt: Date

    /// A job is done when the server has produced (or rejected) the artifact.
    public var isFinished: Bool {
        ["completed", "failed"].contains(status.lowercased())
    }
}

/// The list endpoint wraps its rows in `{"items": […]}`.
public struct Results<Value: Codable & Sendable & Hashable>: Codable, Hashable, Sendable {
    public var items: [Value]
}
