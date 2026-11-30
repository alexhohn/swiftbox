import Foundation

/// What a Homebox CSV file will do once sent to `POST /v1/entities/import`,
/// read on the device so the user can confirm before anything changes.
/// Mirrors the server's reader (`reporting.IOSheet`): comma or tab separator
/// picked from the header line, every row as wide as the header, `HB.*`
/// columns. Rows whose `HB.import_ref` already exists update that item
/// instead of creating a new one.
public struct CSVImportPreview: Sendable, Equatable {
    public enum Problem: Error, Sendable, Equatable {
        /// Empty file, or not text.
        case unreadable
        /// No `HB.name` column: not a Homebox CSV.
        case notHomeboxFormat
        /// Header only.
        case noRows
        /// Data row (1-based, header excluded) with the wrong number of columns.
        case columnCount(row: Int, found: Int, expected: Int)
    }

    /// Data rows (items) in the file.
    public let rowCount: Int
    /// Rows carrying an import reference: they update the item already
    /// imported with that reference, if any.
    public let rowsWithImportRef: Int
    /// Distinct location paths ("Garage / Établi"), created when missing.
    public let locations: [String]
    /// Distinct tags, created when missing.
    public let tags: [String]
    /// Distinct item names, in file order.
    public let names: [String]
    /// A few item names, for the confirmation.
    public var sampleNames: [String] { Array(names.prefix(3)) }

    public static func read(_ data: Data) throws(Problem) -> CSVImportPreview {
        guard !data.isEmpty, var text = String(data: data, encoding: .utf8) else { throw .unreadable }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let header = text.prefix { $0 != "\n" }
        let comma = header.firstIndex(of: ",")
        let tab = header.firstIndex(of: "\t")
        let separator: Unicode.Scalar
        switch (comma, tab) {
        case (nil, nil): throw .notHomeboxFormat
        case let (c?, t?): separator = t > c ? "\t" : ","
        case (nil, _?): separator = "\t"
        default: separator = ","
        }
        let table = CSV.parse(text, separator: separator)
        guard let headers = table.first else { throw .unreadable }
        func column(_ names: String...) -> Int? {
            names.lazy.compactMap { name in headers.firstIndex { $0.trimmingCharacters(in: .whitespaces) == name } }.first
        }
        guard let nameColumn = column("HB.name") else { throw .notHomeboxFormat }
        let rows = table.dropFirst().filter { !($0.count == 1 && $0[0].isEmpty) }
        guard !rows.isEmpty else { throw .noRows }
        for (index, row) in rows.enumerated() where row.count != headers.count {
            throw .columnCount(row: index + 1, found: row.count, expected: headers.count)
        }
        let refColumn = column("HB.import_ref")
        let locationColumn = column("HB.location")
        let tagColumn = column("HB.tags", "HB.labels")

        func distinct(_ values: some Sequence<String>) -> [String] {
            var seen = Set<String>()
            return values.filter { !$0.isEmpty && seen.insert($0).inserted }
        }
        let locations = locationColumn.map { col in
            distinct(rows.map { row in
                row[col].split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }.joined(separator: " / ")
            })
        } ?? []
        let tags = tagColumn.map { col in
            distinct(rows.flatMap { $0[col].split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) } })
        } ?? []
        return CSVImportPreview(
            rowCount: rows.count,
            rowsWithImportRef: refColumn.map { col in rows.filter { !$0[col].trimmingCharacters(in: .whitespaces).isEmpty }.count } ?? 0,
            locations: locations,
            tags: tags,
            names: distinct(rows.map { $0[nameColumn].trimmingCharacters(in: .whitespaces) })
        )
    }
}
