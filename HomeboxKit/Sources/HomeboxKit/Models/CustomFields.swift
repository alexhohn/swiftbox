import Foundation

/// Typed value of a custom field.
///
/// Homebox stores a field as `type` (`text`, `number`, `boolean`, `time`)
/// plus `textValue`, `numberValue` (integer) and `booleanValue`. The web app
/// only shows `textValue`, so every typed value is also written there:
/// numbers keep their decimals in `textValue`, dates use `time` with
/// `YYYY-MM-DD` (the API does not expose `time_value`), booleans are
/// `"true"`/`"false"`.
public enum CustomFieldValue: Hashable, Sendable {
    case text(String)
    case number(Double)
    case boolean(Bool)
    case date(CalendarDay)

    public enum Kind: String, CaseIterable, Sendable {
        case text, number, boolean, date

        /// The server `type` value.
        public var serverType: String { self == .date ? "time" : rawValue }
    }

    public var kind: Kind {
        switch self {
        case .text: .text
        case .number: .number
        case .boolean: .boolean
        case .date: .date
        }
    }

    /// Default value when the user picks a type.
    public static func empty(_ kind: Kind, today: CalendarDay) -> CustomFieldValue {
        switch kind {
        case .text: .text("")
        case .number: .number(0)
        case .boolean: .boolean(false)
        case .date: .date(today)
        }
    }

    /// Converts, keeping what can be kept (e.g. "12" text → 12).
    public func converted(to kind: Kind, today: CalendarDay) -> CustomFieldValue {
        guard kind != self.kind else { return self }
        let text = textValue
        switch kind {
        case .text: return .text(text)
        case .number: return .number(Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0)
        case .boolean: return .boolean(["true", "1", "oui", "yes"].contains(text.lowercased()))
        case .date: return .date(CalendarDay(string: text) ?? today)
        }
    }

    /// What is stored in `textValue` (and what the web app displays).
    public var textValue: String {
        switch self {
        case .text(let text): text
        case .number(let number): Self.format(number)
        case .boolean(let value): value ? "true" : "false"
        case .date(let day): day.description
        }
    }

    static func format(_ number: Double) -> String {
        if number.rounded() == number, abs(number) < 1e15 { return String(Int64(number)) }
        return String(number)
    }
}

extension EntityField {
    /// Reads the typed value, tolerating fields written by the web app
    /// (type `text` with everything in `textValue`).
    public var value: CustomFieldValue {
        switch type {
        case "number":
            return .number(Double(textValue.replacingOccurrences(of: ",", with: ".")) ?? Double(numberValue))
        case "boolean":
            return .boolean(booleanValue)
        case "time":
            return CalendarDay(string: textValue).map(CustomFieldValue.date) ?? .text(textValue)
        default:
            return .text(textValue)
        }
    }

    public init(id: UUID? = nil, name: String, value: CustomFieldValue) {
        let number: Int
        if case .number(let n) = value, n.isFinite, abs(n) < Double(Int32.max) { number = Int(n.rounded()) } else { number = 0 }
        var boolean = false
        if case .boolean(let b) = value { boolean = b }
        self.init(id: id, type: value.kind.serverType, name: name, textValue: value.textValue, numberValue: number, booleanValue: boolean)
    }
}

extension EntityUpdate {
    /// Sets the custom fields in the given order.
    ///
    /// The server keeps no order column: fields come back in creation order.
    /// When existing fields were reordered, they are all sent without IDs so
    /// the server recreates them in the new order; otherwise IDs are kept
    /// and fields are updated in place. Fields left out are deleted.
    public mutating func setFields(_ newFields: [EntityField], original: [EntityField]) {
        let originalIDs = original.compactMap(\.id)
        let keptIDs = newFields.compactMap(\.id).filter(originalIDs.contains)
        let originalOrderOfKept = originalIDs.filter(keptIDs.contains)
        let reordered = keptIDs != originalOrderOfKept
            || Self.insertedBeforeExisting(newFields)
        fields = reordered ? newFields.map { var f = $0; f.id = nil; return f } : newFields
    }

    /// A new field placed before an existing one would come back last.
    private static func insertedBeforeExisting(_ fields: [EntityField]) -> Bool {
        guard let lastExisting = fields.lastIndex(where: { $0.id != nil }) else { return false }
        return fields[..<lastExisting].contains { $0.id == nil }
    }
}
