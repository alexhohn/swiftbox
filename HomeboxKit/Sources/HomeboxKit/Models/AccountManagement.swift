import Foundation

// MARK: - Profile and security

/// `PUT /v1/users/self`: only these two fields can be changed there.
public struct UserProfileUpdate: Codable, Hashable, Sendable {
    public var name: String
    public var email: String

    public init(name: String, email: String) {
        self.name = name
        self.email = email
    }
}

/// `PUT /v1/users/self/change-password`. The server revokes the other sessions.
public struct PasswordChange: Codable, Hashable, Sendable {
    public var current: String
    public var new: String

    public init(current: String, new: String) {
        self.current = current
        self.new = new
    }
}

/// `GET /v1/users/self/api-keys`: metadata only; a key's token is shown once
/// at creation and cannot be recovered later.
public struct APIKey: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userID: UUID
    public var name: String
    public var createdAt: Date
    public var expiresAt: Date?
    public var lastUsedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, expiresAt, lastUsedAt
        case userID = "userId"
    }

    public init(id: UUID, userID: UUID, name: String, createdAt: Date,
                expiresAt: Date?, lastUsedAt: Date?) {
        self.id = id
        self.userID = userID
        self.name = name
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.lastUsedAt = lastUsedAt
    }
}

public struct APIKeyCreation: Codable, Hashable, Sendable {
    public var name: String
    public var expiresAt: Date?

    public init(name: String, expiresAt: Date? = nil) {
        self.name = name
        self.expiresAt = expiresAt
    }
}

/// `POST /v1/users/self/api-keys` returns the raw token only in this response.
public struct CreatedAPIKey: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var userID: UUID
    public var name: String
    public var createdAt: Date
    public var expiresAt: Date?
    public var lastUsedAt: Date?
    public var token: String

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, expiresAt, lastUsedAt, token
        case userID = "userId"
    }

    public init(id: UUID, userID: UUID, name: String, createdAt: Date,
                expiresAt: Date?, lastUsedAt: Date?, token: String) {
        self.id = id
        self.userID = userID
        self.name = name
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.lastUsedAt = lastUsedAt
        self.token = token
    }

    public var metadata: APIKey {
        APIKey(id: id, userID: userID, name: name, createdAt: createdAt,
               expiresAt: expiresAt, lastUsedAt: lastUsedAt)
    }
}

// MARK: - Collections

/// `GET /v1/currencies`: supported ISO 4217 codes for a collection.
public struct Currency: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var code: String
    public var local: String
    public var symbol: String
    public var decimals: Int

    public var id: String { code }

    public init(name: String, code: String, local: String, symbol: String, decimals: Int) {
        self.name = name
        self.code = code
        self.local = local
        self.symbol = symbol
        self.decimals = decimals
    }
}

public struct GroupCreation: Codable, Hashable, Sendable {
    public var name: String

    public init(name: String) { self.name = name }
}

/// `PUT /v1/groups`. The collection is chosen by the `X-Tenant` header.
public struct GroupUpdate: Codable, Hashable, Sendable {
    public var name: String
    public var currency: String

    public init(name: String, currency: String) {
        self.name = name
        self.currency = currency
    }
}

// MARK: - Purchase price over time

public struct ValueOverTimeEntry: Codable, Hashable, Sendable, Identifiable {
    public var date: Date
    public var value: Double
    public var name: String

    public init(date: Date, value: Double, name: String) {
        self.date = date
        self.value = value
        self.name = name
    }

    public var id: String { "\(date.timeIntervalSince1970)-\(name)" }
}

/// `GET /v1/groups/statistics/purchase-price`.
public struct ValueOverTime: Codable, Hashable, Sendable {
    public var valueAtStart: Double
    public var valueAtEnd: Double
    public var start: Date
    public var end: Date
    public var entries: [ValueOverTimeEntry]

    public init(valueAtStart: Double, valueAtEnd: Double, start: Date, end: Date,
                entries: [ValueOverTimeEntry]) {
        self.valueAtStart = valueAtStart
        self.valueAtEnd = valueAtEnd
        self.start = start
        self.end = end
        self.entries = entries
    }
}
