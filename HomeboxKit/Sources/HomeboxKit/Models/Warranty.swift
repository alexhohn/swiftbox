import Foundation

/// `GET /v1/groups`: the collection, with its currency (ISO 4217, upper case).
public struct HomeboxGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var currency: String?

    public init(id: UUID, name: String, currency: String?) {
        self.id = id
        self.name = name
        self.currency = currency
    }
}

/// Warranty state of an item on a given day.
public enum WarrantyStatus: Hashable, Sendable {
    case none
    case lifetime
    /// Still covered, until this day (inclusive).
    case until(CalendarDay)
    case expired(CalendarDay)

    public init(lifetime: Bool, expires: CalendarDay?, today: CalendarDay) {
        if lifetime {
            self = .lifetime
        } else if let expires {
            self = expires < today ? .expired(expires) : .until(expires)
        } else {
            self = .none
        }
    }

    /// Covered, and the warranty ends within `days` days (today included).
    public func expiresSoon(today: CalendarDay, within days: Int = 30, calendar: Calendar = .current) -> Bool {
        guard case .until(let end) = self, let limit = today.adding(days: days, calendar: calendar) else { return false }
        return end <= limit
    }
}

extension CalendarDay {
    public func adding(days: Int, calendar: Calendar = .current) -> CalendarDay? {
        guard let date = calendar.date(from: dateComponents),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        let c = calendar.dateComponents([.year, .month, .day], from: moved)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        return CalendarDay(year: y, month: m, day: d)
    }

    public static func today(calendar: Calendar = .current) -> CalendarDay {
        let c = calendar.dateComponents([.year, .month, .day], from: Date())
        return CalendarDay(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }
}

extension Entity {
    public func warrantyStatus(today: CalendarDay) -> WarrantyStatus {
        WarrantyStatus(lifetime: lifetimeWarranty, expires: warrantyExpires, today: today)
    }

    /// True when the purchase, warranty or sale section has something to show.
    public var hasPurchaseOrWarrantyInfo: Bool {
        purchasePrice != 0 || !purchaseFrom.isEmpty || purchaseDate != nil
            || lifetimeWarranty || warrantyExpires != nil || !warrantyDetails.isEmpty
            || soldDate != nil || soldPrice != 0 || !soldTo.isEmpty || !soldNotes.isEmpty
    }
}

/// One item of the CSV export, reduced to what warranty reminders need.
///
/// The entity list endpoint does not return warranty dates and has no
/// warranty filter; `GET /v1/entities/export` returns them all in one CSV.
public struct WarrantyRow: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var assetID: AssetID?
    public var lifetime: Bool
    public var expires: CalendarDay?

    public func status(today: CalendarDay) -> WarrantyStatus {
        WarrantyStatus(lifetime: lifetime, expires: expires, today: today)
    }

    /// Rows of the export whose `HB.url` points to an item. Unknown columns
    /// and malformed rows are skipped.
    public static func parse(csv data: Data) -> [WarrantyRow] {
        let table = CSV.parse(String(decoding: data, as: UTF8.self))
        guard let header = table.first else { return [] }
        func column(_ name: String) -> Int? { header.firstIndex(of: name) }
        guard let url = column("HB.url"), let name = column("HB.name") else { return [] }
        let expires = column("HB.warranty_expires")
        let lifetime = column("HB.lifetime_warranty")
        let asset = column("HB.asset_id")
        return table.dropFirst().compactMap { row in
            func value(_ index: Int?) -> String? {
                guard let index, index < row.count else { return nil }
                return row[index]
            }
            // `HB.url` is `<base>/item/<uuid>`, or just `/item/<uuid>` when
            // the server does not know its public address.
            guard let link = value(url),
                  case .item(let id)? = ScannedCode.labelKind(path: URL(string: link)?.path() ?? link)
            else { return nil }
            return WarrantyRow(
                id: id,
                name: value(name) ?? "",
                assetID: value(asset).flatMap(ScannedCode.parseAssetID),
                lifetime: value(lifetime).map { $0.lowercased() == "true" } ?? false,
                expires: value(expires).flatMap { $0.isEmpty ? nil : CalendarDay(string: $0) }
            )
        }
    }
}

/// Minimal RFC 4180 reader (quoted fields, doubled quotes, CRLF, newlines in quotes).
enum CSV {
    static func parse(_ text: String, separator: Unicode.Scalar = ",") -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = Array(text.unicodeScalars).makeIterator()
        var pending: Unicode.Scalar? = nil
        func next() -> Unicode.Scalar? {
            if let p = pending { pending = nil; return p }
            return iterator.next()
        }
        while let c = next() {
            if inQuotes {
                if c == "\"" {
                    if let n = next() {
                        if n == "\"" { field.unicodeScalars.append("\"") } else { inQuotes = false; pending = n }
                    } else { inQuotes = false }
                } else {
                    field.unicodeScalars.append(c)
                }
                continue
            }
            if c == separator { row.append(field); field = ""; continue }
            switch c {
            case "\"": inQuotes = true
            case "\r": continue
            case "\n":
                row.append(field); field = ""
                rows.append(row); row = []
            default: field.unicodeScalars.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
