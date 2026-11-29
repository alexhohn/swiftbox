import Foundation

/// JSON coding conventions of the Homebox server (Go backend).
///
/// - Timestamps are RFC 3339 with a variable number of fractional digits
///   and a numeric offset, e.g. `2026-11-29T14:55:54.90907+01:00`.
/// - "Empty" values are serialized as Go zero values rather than `null`:
///   `""` for dates and asset IDs, `00000000-0000-0000-0000-000000000000`
///   for UUIDs. The decoders below turn those into `nil`.
public enum HomeboxCoding {
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = parseTimestamp(string) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid RFC 3339 timestamp: \(string)"
                )
            }
            return date
        }
        return decoder
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// Parses RFC 3339 timestamps with or without fractional seconds.
    public static func parseTimestamp(_ string: String) -> Date? {
        if let date = try? Date(string, strategy: fractional) { return date }
        if let date = try? Date(string, strategy: Date.ISO8601FormatStyle()) { return date }
        return nil
    }

    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static let zeroUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
}

// MARK: - Zero-value aware optional decoding
//
// The synthesized `Decodable` conformances in this module pick these more
// specific overloads over the generic `decodeIfPresent`, so every optional
// field of these types gets the Go zero-value handling for free.

extension KeyedDecodingContainer {
    func decodeIfPresent(_ type: UUID.Type, forKey key: Key) throws -> UUID? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        let string = try decode(String.self, forKey: key)
        if string.isEmpty { return nil }
        guard let uuid = UUID(uuidString: string) else {
            throw DecodingError.dataCorruptedError(
                forKey: key, in: self, debugDescription: "Invalid UUID: \(string)"
            )
        }
        return uuid == HomeboxCoding.zeroUUID ? nil : uuid
    }

    func decodeIfPresent(_ type: CalendarDay.Type, forKey key: Key) throws -> CalendarDay? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        let string = try decode(String.self, forKey: key)
        if string.isEmpty { return nil }
        guard let day = CalendarDay(string: string) else {
            throw DecodingError.dataCorruptedError(
                forKey: key, in: self, debugDescription: "Invalid date: \(string)"
            )
        }
        return day
    }

    func decodeIfPresent(_ type: AssetID.Type, forKey key: Key) throws -> AssetID? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        let string = try decode(String.self, forKey: key)
        if string.isEmpty { return nil }
        guard let id = AssetID(string: string) else {
            throw DecodingError.dataCorruptedError(
                forKey: key, in: self, debugDescription: "Invalid asset ID: \(string)"
            )
        }
        return id
    }
}

/// Wraps a value so a struct can hold an optional instance of its own type.
public final class Indirect<Value: Codable & Sendable & Hashable>: Codable, Sendable, Hashable {
    public let value: Value
    public init(_ value: Value) { self.value = value }
    public init(from decoder: Decoder) throws {
        value = try Value(from: decoder)
    }
    public func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
    public static func == (lhs: Indirect, rhs: Indirect) -> Bool { lhs.value == rhs.value }
    public func hash(into hasher: inout Hasher) { hasher.combine(value) }
}
