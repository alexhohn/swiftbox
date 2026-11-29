import Foundation

/// A calendar date without time, as used by Homebox for purchase, warranty
/// and sale dates. The server sends `YYYY-MM-DD` (or `""` when unset).
public struct CalendarDay: Codable, Hashable, Sendable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Accepts `YYYY-MM-DD`, `MM/DD/YYYY` and RFC 3339 (date part), like the server.
    public init?(string: String) {
        let parts: [Int]
        if string.contains("/") {
            let p = string.split(separator: "/").compactMap { Int($0) }
            guard p.count == 3 else { return nil }
            parts = [p[2], p[0], p[1]]
        } else {
            let datePart = string.prefix(10)
            let p = datePart.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3 else { return nil }
            parts = p
        }
        guard (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var dateComponents: DateComponents {
        DateComponents(year: year, month: month, day: day)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let day = CalendarDay(string: string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(string)")
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

/// Human-readable sequential asset identifier, serialized as `000-123`.
public struct AssetID: Codable, Hashable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public init?(string: String) {
        let digits = string.replacingOccurrences(of: "-", with: "")
        guard let value = Int(digits), value > 0 else { return nil }
        rawValue = value
    }

    /// `000-123` formatting, identical to the server.
    public var description: String {
        let padded = String(format: "%06d", rawValue)
        let split = padded.index(padded.startIndex, offsetBy: 3)
        return "\(padded[..<split])-\(padded[split...])"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let id = AssetID(string: string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid asset ID: \(string)")
        }
        self = id
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public static func < (lhs: AssetID, rhs: AssetID) -> Bool { lhs.rawValue < rhs.rawValue }
}
