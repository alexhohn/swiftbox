import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample

@MainActor
@Suite("Scan resolution")
struct ScanResolverTests {
    let server = URL(string: "http://homebox.local:7745")!

    private func resolve(_ payload: String, api: MockInventoryAPI = MockInventoryAPI()) async throws -> ScanOutcome {
        try await ScanResolver.resolve(ScannedCode.parse(payload, server: server), api: api)
    }

    @Test func assetLabelOpensTheItem() async throws {
        // The sample drill has asset ID 000-012.
        #expect(try await resolve("http://homebox.local:7745/a/000-012") == .open(.item(Sample.drillID)))
        #expect(try await resolve("12") == .open(.item(Sample.drillID)))
    }

    @Test func unknownAssetIsReported() async throws {
        guard case .message(let message) = try await resolve("000-999") else {
            Issue.record("expected a message"); return
        }
        #expect(message.contains("000-999"))
    }

    @Test func unknownAssetFromAnotherServerSaysSo() async throws {
        guard case .message(let message) = try await resolve("https://other.example/a/000-999") else {
            Issue.record("expected a message"); return
        }
        #expect(message.contains("other.example"))
    }

    @Test func itemAndLocationLabels() async throws {
        let item = "http://homebox.local:7745/item/\(Sample.drillID.uuidString.lowercased())"
        #expect(try await resolve(item) == .open(.item(Sample.drillID)))
        let api = MockInventoryAPI()
        api.items.append(Entity.sample(id: Sample.kitchenID, name: "Cuisine", type: Sample.locationType))
        let location = "http://homebox.local:7745/location/\(Sample.kitchenID.uuidString.lowercased())"
        #expect(try await resolve(location, api: api) == .open(.location(Sample.kitchenID)))
    }

    @Test func missingEntityIsAMessageNotAnError() async throws {
        let outcome = try await resolve("http://homebox.local:7745/item/\(UUID().uuidString)")
        guard case .message = outcome else { Issue.record("expected a message"); return }
    }

    @Test func productBarcodeProposesANewItem() async throws {
        #expect(try await resolve("3017620422003") == .createItem(barcode: "3017620422003"))
        let model = ItemEditorModel(
            mode: .create(locationID: nil, barcode: "3017620422003"),
            lastLocation: LastLocationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        )
        #expect(model.description.contains("3017620422003"))
        #expect(model.isNew)
    }

    @Test func productBarcodeOpensTheMatchingItem() async throws {
        let api = MockInventoryAPI()
        api.items.append(Entity.sample(id: Sample.invoiceID, name: "3017620422003"))
        #expect(try await resolve("3017620422003", api: api) == .open(.item(Sample.invoiceID)))
    }

    @Test func productBarcodeWithSeveralMatchesShowsTheResults() async throws {
        let api = MockInventoryAPI()
        api.items.append(Entity.sample(id: Sample.invoiceID, name: "3017620422003"))
        api.items.append(Entity.sample(id: Sample.kitchenID, name: "3017620422003 spare"))
        #expect(try await resolve("3017620422003", api: api) == .showMatches(barcode: "3017620422003"))
    }

    @Test func productBarcodeDoesNotOpenALocation() async throws {
        let api = MockInventoryAPI()
        api.items.append(Entity.sample(id: Sample.kitchenID, name: "3017620422003", type: Sample.locationType))
        #expect(try await resolve("3017620422003", api: api) == .createItem(barcode: "3017620422003"))
    }

    @Test func barcodeLookupFailureStillProposesANewItem() async throws {
        let api = MockInventoryAPI()
        api.error = HomeboxError.transport("offline")
        #expect(try await resolve("3017620422003", api: api) == .createItem(barcode: "3017620422003"))
    }

    @Test func foreignAndUnknownCodes() async throws {
        guard case .message = try await resolve("https://www.example.com/promo") else { Issue.record("url"); return }
        guard case .message = try await resolve("bonjour") else { Issue.record("text"); return }
    }

    @Test func serverErrorsPropagate() async {
        let api = MockInventoryAPI()
        api.error = HomeboxError.transport("offline")
        await #expect(throws: HomeboxError.transport("offline")) {
            _ = try await ScanResolver.resolve(ScannedCode.parse("000-012"), api: api)
        }
    }
}
