import Foundation
import HomeboxKit
import Observation

/// Settings › Import / Export: the CSV export shared from the server, and a
/// Homebox CSV checked on the device before it is sent for import.
@MainActor
@Observable
final class CSVTransferModel {
    struct ExportedFile: Equatable {
        let url: URL
        /// Rows in the file (items and locations), `nil` if it has none.
        let rowCount: Int?
    }

    struct PendingImport: Equatable {
        let filename: String
        let data: Data
        let preview: CSVImportPreview
    }

    struct ImportResult: Equatable {
        let filename: String
        let rowCount: Int
        /// Item counts from the statistics, when the server answered.
        let itemsBefore: Int?
        let itemsAfter: Int?

        var itemsAdded: Int? {
            guard let itemsBefore, let itemsAfter else { return nil }
            return max(0, itemsAfter - itemsBefore)
        }
    }

    private(set) var exported: ExportedFile?
    private(set) var isExporting = false
    private(set) var isImporting = false
    var pending: PendingImport?
    private(set) var result: ImportResult?
    /// Why the chosen file cannot be imported (checked on the device).
    var fileProblem: String?
    var errorMessage: String?

    let directory: URL

    init(directory: URL = FileManager.default.temporaryDirectory.appending(path: "CSV Export", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    // MARK: Export

    func export(api: any InventoryAPI, now: Date = .now) async throws {
        isExporting = true
        defer { isExporting = false }
        exported = nil
        let data = try await api.exportCSV()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: Self.exportFilename(now: now))
        try data.write(to: url, options: .atomic)
        exported = ExportedFile(url: url, rowCount: try? CSVImportPreview.read(data).rowCount)
    }

    /// `homebox-2026-11-30.csv`, like the web export, without the time.
    static func exportFilename(now: Date, calendar: Calendar = .current) -> String {
        let day = CalendarDay(date: now, calendar: calendar)
        return "homebox-\(day.description).csv"
    }

    // MARK: Import

    /// Reads the file picked with `fileImporter` and checks it.
    func choose(fileAt url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            choose(data: try Data(contentsOf: url), filename: url.lastPathComponent)
        } catch {
            pending = nil
            fileProblem = String(localized: "The file could not be read.")
        }
    }

    func choose(data: Data, filename: String) {
        result = nil
        errorMessage = nil
        do {
            pending = PendingImport(filename: filename, data: data, preview: try CSVImportPreview.read(data))
            fileProblem = nil
        } catch {
            pending = nil
            fileProblem = Self.message(for: error)
        }
    }

    func cancelImport() {
        pending = nil
    }

    func confirmImport(api: any InventoryAPI) async throws {
        guard let pending else { return }
        isImporting = true
        defer { isImporting = false }
        let before = try? await api.statistics().totalItems
        try await api.importCSV(pending.data, filename: pending.filename)
        let after = try? await api.statistics().totalItems
        result = ImportResult(filename: pending.filename, rowCount: pending.preview.rowCount,
                              itemsBefore: before, itemsAfter: after)
        self.pending = nil
    }

    static func message(for problem: CSVImportPreview.Problem) -> String {
        switch problem {
        case .unreadable:
            String(localized: "This file is empty or is not a text file.")
        case .notHomeboxFormat:
            String(localized: "This is not a Homebox CSV: the HB.name column is missing. Start from an export of your inventory.")
        case .noRows:
            String(localized: "This file has column names but no items.")
        case let .columnCount(row, found, expected):
            String(localized: "Row \(row) has \(found) columns instead of \(expected).")
        }
    }
}

