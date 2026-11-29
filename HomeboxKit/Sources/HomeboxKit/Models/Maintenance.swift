import Foundation

/// A maintenance log entry (`repo.MaintenanceEntryWithDetails`).
///
/// The server sends `cost` as a JSON string (`"cost,string"` in Go) and
/// empty dates as `""`. An entry is done once `completedDate` is set.
public struct MaintenanceEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var description: String
    public var cost: Double
    public var scheduledDate: CalendarDay?
    public var completedDate: CalendarDay?
    /// Only in `GET /v1/maintenance` (all items) and the item log.
    public var itemName: String?
    public var itemID: UUID?

    public var isCompleted: Bool { completedDate != nil }

    public init(id: UUID = UUID(), name: String, description: String = "", cost: Double = 0,
                scheduledDate: CalendarDay? = nil, completedDate: CalendarDay? = nil,
                itemName: String? = nil, itemID: UUID? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.cost = cost
        self.scheduledDate = scheduledDate
        self.completedDate = completedDate
        self.itemName = itemName
        self.itemID = itemID
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, cost, scheduledDate, completedDate, itemName
        case itemID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        cost = try Self.decodeCost(c)
        scheduledDate = try c.decodeIfPresent(CalendarDay.self, forKey: .scheduledDate)
        completedDate = try c.decodeIfPresent(CalendarDay.self, forKey: .completedDate)
        itemName = try c.decodeIfPresent(String.self, forKey: .itemName)
        itemID = try c.decodeIfPresent(UUID.self, forKey: .itemID)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(description, forKey: .description)
        try c.encode(String(cost), forKey: .cost)
        try c.encode(scheduledDate?.description ?? "", forKey: .scheduledDate)
        try c.encode(completedDate?.description ?? "", forKey: .completedDate)
        try c.encodeIfPresent(itemName, forKey: .itemName)
        try c.encodeIfPresent(itemID, forKey: .itemID)
    }

    static func decodeCost(_ c: KeyedDecodingContainer<CodingKeys>) throws -> Double {
        if let string = try? c.decode(String.self, forKey: .cost) { return Double(string) ?? 0 }
        return try c.decodeIfPresent(Double.self, forKey: .cost) ?? 0
    }
}

/// Body of `POST /v1/entities/{id}/maintenance` and `PUT /v1/maintenance/{id}`.
/// The server requires a scheduled or a completed date (or both).
public struct MaintenanceInput: Encodable, Hashable, Sendable {
    public var name: String
    public var description: String
    public var cost: Double
    public var scheduledDate: CalendarDay?
    public var completedDate: CalendarDay?

    public init(name: String, description: String = "", cost: Double = 0,
                scheduledDate: CalendarDay? = nil, completedDate: CalendarDay? = nil) {
        self.name = name
        self.description = description
        self.cost = cost
        self.scheduledDate = scheduledDate
        self.completedDate = completedDate
    }

    public init(entry: MaintenanceEntry) {
        self.init(name: entry.name, description: entry.description, cost: entry.cost,
                  scheduledDate: entry.scheduledDate, completedDate: entry.completedDate)
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (scheduledDate != nil || completedDate != nil) && cost >= 0
    }

    enum CodingKeys: String, CodingKey { case name, description, cost, scheduledDate, completedDate }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(description, forKey: .description)
        // Go `json:"cost,string"`: the number must be sent as a string.
        try c.encode(String(cost), forKey: .cost)
        try c.encode(scheduledDate?.description ?? "", forKey: .scheduledDate)
        try c.encode(completedDate?.description ?? "", forKey: .completedDate)
    }
}

public enum MaintenanceStatus: String, Sendable {
    case scheduled, completed, both
}
