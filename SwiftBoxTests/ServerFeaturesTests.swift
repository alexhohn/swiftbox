import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("Server features")
struct ServerFeaturesTests {
    private func makeCache() -> OfflineCache {
        OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "SwiftBoxServer-\(UUID().uuidString)"))
    }

    @Test func productLookupAndQRCodeAreRecorded() async throws {
        let api = MockInventoryAPI()
        let products = try await api.productSearch(barcode: Sample.productBarcode)
        #expect(products.first?.item.name == Demo.shampoo)
        #expect(api.productSearches == [Sample.productBarcode])

        let image = try await api.qrcode(data: "http://homebox.test/item/\(Sample.drillID.uuidString)")
        #expect(!image.isEmpty)
        #expect(api.qrCodesRequested.count == 1)
    }

    @Test func entityTypeCRUDUpdatesTheList() async throws {
        let api = MockInventoryAPI()
        let created = try await api.createEntityType(EntityTypeCreate(name: "Consommable", icon: "package"))
        #expect(api.types.contains { $0.id == created.id })
        _ = try await api.updateEntityType(EntityTypeUpdate(id: created.id, name: "Fourniture", isLocation: false, icon: "package"))
        #expect(api.types.first { $0.id == created.id }?.name == "Fourniture")
        try await api.deleteEntityType(id: created.id)
        #expect(!api.types.contains { $0.id == created.id })
        #expect(api.createdTypes.count == 1)
        #expect(api.updatedTypes.count == 1)
        #expect(api.deletedTypes == [created.id])
    }

    @Test func notifierCRUDAndTestAreRecorded() async throws {
        let api = MockInventoryAPI()
        #expect(try await api.notifiers().first?.name == "Home Assistant")
        let created = try await api.createNotifier(NotifierCreate(name: "Alerte", url: "http://a.test"))
        _ = try await api.updateNotifier(id: created.id, NotifierUpdate(name: "Alerte 2", url: "http://b.test", isActive: false))
        try await api.testNotifier(url: created.url)
        try await api.deleteNotifier(id: created.id)
        #expect(api.notifierCreations.count == 1)
        #expect(api.notifierUpdates.count == 1)
        #expect(api.testedNotifierURLs.count == 1)
        #expect(api.deletedNotifiers == [created.id])
    }

    @Test func exportJobsAndZipRestoreAreRecorded() async throws {
        let api = MockInventoryAPI()
        #expect(try await api.collectionExports().first?.isFinished == true)
        let started = try await api.startCollectionExport()
        #expect(started.status == "pending")
        _ = try await api.collectionExport(id: Sample.exportJobID)
        let zip = try await api.downloadCollectionExport(id: Sample.exportJobID)
        #expect(!zip.isEmpty)
        let restored = try await api.importCollectionZip(Data("PK".utf8), filename: "backup.zip")
        #expect(restored.kind == "import")
        try await api.deleteCollectionExport(id: started.id)
        #expect(api.zipImports == ["backup.zip"])
        #expect(api.exportsDeleted == [started.id])
    }

    @Test func aSubmittedExportJobAppearsOnceAndFinishesOnPolling() async throws {
        let api = MockInventoryAPI()
        #expect(try await api.collectionExports().count == 1)
        let job = try await api.startCollectionExport()
        #expect(try await api.collectionExports().count == 2)
        #expect(try await api.collectionExport(id: job.id).isFinished)
        #expect(try await api.collectionExports().count == 2)
    }

    @Test func settingsReadsAreCachedAndWritesNeedTheNetwork() async throws {
        let base = MockInventoryAPI()
        let connectivity = ConnectivityModel(monitorNetwork: false)
        let api = CachingInventoryAPI(base: base, cache: makeCache(), connectivity: connectivity)

        let notifiers = try await api.notifiers()
        let jobs = try await api.collectionExports()
        let products = try await api.productSearch(barcode: Sample.productBarcode)
        connectivity.networkChanged(available: false)
        #expect(try await api.notifiers() == notifiers)
        #expect(try await api.collectionExports() == jobs)
        #expect(try await api.productSearch(barcode: Sample.productBarcode) == products)

        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.createNotifier(NotifierCreate(name: "Hors ligne", url: "http://a.test"))
        }
        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.startCollectionExport()
        }
        #expect(base.notifierCreations.isEmpty)
    }

    @Test func itemEditorSendsTheSelectedTypeOnCreateAndEdit() async throws {
        let api = MockInventoryAPI()
        let created = ItemEditorModel(mode: .create(locationID: nil))
        created.name = "Câble USB"
        created.typeID = Sample.consumableTypeID
        _ = try await created.save(api: api)
        #expect(api.created.last?.entityTypeId == Sample.consumableTypeID)

        let item = try #require(api.items.first { $0.id == Sample.drillID })
        let editing = ItemEditorModel(mode: .edit(item))
        #expect(editing.typeID == item.entityType?.id)
        let replacement = try await api.createEntityType(EntityTypeCreate(name: "Outillage", isLocation: false))
        editing.typeID = replacement.id
        _ = try await editing.save(api: api)
        #expect(api.updates.last?.entityTypeId == replacement.id)
    }

    @Test func applyingAProductKeepsTextTheUserAlreadyTyped() throws {
        let model = ItemEditorModel(mode: .create(locationID: nil, barcode: Sample.productBarcode))
        model.name = "Mon shampoing"
        let product = try HomeboxCoding.makeDecoder().decode(BarcodeProduct.self, from: Data(#"""
        {"barcode":"3600522058124","item":{"name":"Shampoing","quantity":1,"description":"250 ml","tagIds":[]},
         "manufacturer":"Marque","modelNumber":"","search_engine_name":"openfacts"}
        """#.utf8))
        model.apply(product)
        #expect(model.name == "Mon shampoing")
        #expect(model.description.contains("250 ml"))
        #expect(model.description.contains("Marque"))
    }
}
