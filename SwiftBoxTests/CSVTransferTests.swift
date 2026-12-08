import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("CSV import and export")
struct CSVTransferTests {
    private func model() -> CSVTransferModel {
        CSVTransferModel(directory: FileManager.default.temporaryDirectory.appending(path: "csv-tests-\(UUID().uuidString)"))
    }

    @Test func exportWritesADatedFileToShare() async throws {
        let api = MockInventoryAPI()
        let model = model()
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 9)))
        try await model.export(api: api, now: now)
        let exported = try #require(model.exported)
        #expect(exported.url.lastPathComponent == "homebox-2026-11-30.csv")
        #expect(try Data(contentsOf: exported.url) == (try await api.exportCSV()))
        #expect(exported.rowCount == api.items.count)
        #expect(!model.isExporting)
    }

    @Test func importNeedsConfirmationThenReportsCounts() async throws {
        let api = MockInventoryAPI()
        let model = model()
        let csv = "HB.import_ref,HB.location,HB.tags,HB.name\n,Garage,Outils,Scie sauteuse\nr1,Garage / Établi,,Niveau à bulle\n"
        model.choose(data: Data(csv.utf8), filename: "nouveaux.csv")
        let pending = try #require(model.pending)
        #expect(pending.preview.rowCount == 2)
        #expect(pending.preview.rowsWithImportRef == 1)
        #expect(api.imports.isEmpty) // nothing sent before confirming

        let before = api.items.count
        try await model.confirmImport(api: api)
        #expect(api.imports == ["nouveaux.csv"])
        #expect(model.pending == nil)
        let result = try #require(model.result)
        #expect(result.rowCount == 2)
        #expect(result.itemsBefore == before && result.itemsAfter == before + 2)
        #expect(result.itemsAdded == 2)
    }

    @Test func badFilesAreRefusedOnTheDevice() {
        let model = model()
        model.choose(data: Data("Nom,Quantité\nVis,3\n".utf8), filename: "autre.csv")
        #expect(model.pending == nil)
        #expect(model.fileProblem?.contains("HB.name") == true)
        model.choose(data: Data("HB.name,HB.location\nVis\n".utf8), filename: "cassé.csv")
        #expect(model.fileProblem != nil)
        model.choose(data: Data("HB.name,HB.quantity\nVis,3\n".utf8), filename: "ok.csv")
        #expect(model.fileProblem == nil && model.pending != nil)
        model.cancelImport()
        #expect(model.pending == nil)
    }

    @Test func serverErrorKeepsTheFileForRetry() async throws {
        let api = MockInventoryAPI()
        let model = model()
        model.choose(data: Data("HB.name,HB.quantity\nVis,3\n".utf8), filename: "ok.csv")
        api.error = HomeboxError.server(status: 500, message: "boom")
        await #expect(throws: HomeboxError.self) { try await model.confirmImport(api: api) }
        #expect(model.pending != nil)
        #expect(model.result == nil)
        #expect(!model.isImporting)
    }

    @Test func importIsRefusedOffline() async throws {
        let connectivity = ConnectivityModel(monitorNetwork: false)
        connectivity.networkChanged(available: false)
        let cache = OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "csv-cache-\(UUID().uuidString)"))
        let api = CachingInventoryAPI(base: MockInventoryAPI(), cache: cache, connectivity: connectivity)
        let model = model()
        model.choose(data: Data("HB.name,HB.quantity\nVis,3\n".utf8), filename: "ok.csv")
        await #expect(throws: OfflineWriteError.self) { try await model.confirmImport(api: api) }
    }

    @Test func statisticsFollowServerRules() async throws {
        let api = MockInventoryAPI()
        let stats = try await api.statistics()
        #expect(stats.totalItems == api.items.count)
        #expect(stats.totalLocations == 3)
        // Drill: 189.90 × 1, on the workbench.
        #expect(stats.totalItemPrice == 189.9)
        #expect(try await api.locationTotals().map(\.name) == [Demo.workbench])
        #expect(try await api.tagTotals().count == 2)
    }
}
