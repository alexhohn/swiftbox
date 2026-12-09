import CoreGraphics
import Foundation
import HomeboxKit
import Testing
import UIKit
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample

/// Returns fixed suggestions, or throws.
private struct StubAnalyzer: PhotoIntakeAnalyzer {
    var items: [SuggestedItem] = []
    var error: Error?

    func suggestItems(in photos: [CGImage], outputLanguage: String) async throws -> [SuggestedItem] {
        if let error { throw error }
        return items
    }
}

@MainActor
@Suite("Add from Photos")
struct PhotoIntakeTests {
    private func lastLocation() -> LastLocationStore {
        LastLocationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    private func photo() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
    }

    private func item(_ name: String, quantity: Int = 1, category: String = "", photo: Int = 0) -> SuggestedItem {
        SuggestedItem(name: name, quantity: quantity, description: "", category: category, photoIndex: photo)
    }

    // MARK: Cleaning and type matching

    @Test func cleaningMergesRepeatedNamesAndClampsValues() {
        let cleaned = PhotoIntake.cleaned([
            item("  Pliers "),
            item(""),
            item("pliers", quantity: 2, photo: 1),
            item("Pliérs"),
            item("Knife", quantity: 0, photo: 7),
            item("knife", quantity: 998),
        ], photoCount: 2)
        #expect(cleaned.map(\.name) == ["Pliers", "Knife"])
        #expect(cleaned.map(\.quantity) == [4, 999])
        #expect(cleaned.map(\.photoIndex) == [0, 1])
    }

    @Test func typeMatchingIgnoresCaseAndAccentsAndSkipsLocations() {
        let tools = EntityType.sample(name: "Outils électriques", isLocation: false)
        let kitchen = EntityType.sample(name: "Kitchen", isLocation: false)
        let shelf = EntityType.sample(name: "Tools shelf", isLocation: true)
        let types = [tools, kitchen, shelf]
        #expect(PhotoIntakeModel.matchType(category: "KITCHEN", in: types) == kitchen.id)
        #expect(PhotoIntakeModel.matchType(category: "outils", in: types) == tools.id)
        #expect(PhotoIntakeModel.matchType(category: "Tools", in: types) == nil)
        #expect(PhotoIntakeModel.matchType(category: " ", in: types) == nil)
    }

    // MARK: Analysis

    @Test func analysisFillsTheRowsWithMatchedTypes() async {
        let model = PhotoIntakeModel(locationID: Sample.workbenchID, lastLocation: lastLocation())
        model.addPhoto(photo())
        let analyzer = StubAnalyzer(items: [item("Hammer", quantity: 2, category: "item"), item("hammer")])
        await model.analyze(with: analyzer, itemTypes: [Sample.itemType], outputLanguage: "English")
        #expect(model.phase == .reviewing)
        #expect(model.rows.map(\.name) == ["Hammer"])
        #expect(model.rows.first?.quantity == 3)
        #expect(model.rows.first?.typeID == Sample.itemType.id)
        #expect(model.errorMessage == nil)
    }

    @Test func analysisErrorKeepsThePhotos() async {
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        model.addPhoto(photo())
        await model.analyze(with: StubAnalyzer(error: PhotoIntakeError.tooMuchContent), itemTypes: [], outputLanguage: "English")
        #expect(model.phase == .choosingPhotos)
        #expect(model.photos.count == 1)
        #expect(model.errorMessage == PhotoIntakeError.tooMuchContent.errorDescription)
    }

    @Test func diagnosticsKeepTheRawAnswerAndTheUnderlyingError() async throws {
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        model.addPhoto(photo())
        await model.analyze(with: StubAnalyzer(items: [item("Pliers"), item("pliers")]), itemTypes: [], outputLanguage: "French")
        let first = try #require(model.diagnostics)
        #expect(first.rawItems.count == 2 && first.keptCount == 1)
        #expect(first.photoSizes == ["40×30"])
        #expect(first.report.contains("Items: 2 returned, 1 kept"))
        #expect(first.report.contains("language: French"))

        model.startOver()
        let failure = PhotoIntakeAnalysisError(reason: .refused, underlying: "guardrailViolation(…)")
        await model.analyze(with: StubAnalyzer(error: failure), itemTypes: [], outputLanguage: "French")
        #expect(model.errorMessage == PhotoIntakeError.refused.errorDescription)
        #expect(model.diagnostics?.error == "guardrailViolation(…)")
        #expect(model.diagnostics?.report.contains("Error: guardrailViolation(…)") == true)
    }

    @Test func nothingRecognizedSaysSo() async {
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        model.addPhoto(photo())
        await model.analyze(with: StubAnalyzer(), itemTypes: [], outputLanguage: "English")
        #expect(model.rows.isEmpty)
        #expect(model.errorMessage != nil)
    }

    @Test func photosAreLimited() {
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        for _ in 0..<(PhotoIntake.maxPhotos + 2) { model.addPhoto(photo()) }
        #expect(model.photos.count == PhotoIntake.maxPhotos)
        #expect(!model.canAddPhotos)
    }

    // MARK: Saving

    @Test func savingCreatesTheKeptItemsInTheLocationWithTheirPhoto() async throws {
        let api = MockInventoryAPI()
        let store = lastLocation()
        let model = PhotoIntakeModel(locationID: Sample.workbenchID, lastLocation: store)
        model.addPhoto(photo())
        model.addPhoto(photo())
        await model.analyze(
            with: StubAnalyzer(items: [item("Hammer", category: "Item"), item("Tape measure", quantity: 3, photo: 1), item("Mystery")]),
            itemTypes: [Sample.itemType],
            outputLanguage: "English"
        )
        model.rows[2].isIncluded = false
        model.rows[1].name = "  Tape measure 5 m "

        let result = try await model.save(api: api)

        #expect(result == .init(created: 2, failedPhotos: 0))
        #expect(api.created.map(\.name) == ["Hammer", "Tape measure 5 m"])
        #expect(api.created.map(\.quantity) == [1, 3])
        #expect(api.created.allSatisfy { $0.parentId == Sample.workbenchID })
        #expect(api.created.first?.entityTypeId == Sample.itemType.id)
        #expect(api.uploads.count == 2)
        #expect(api.uploads.allSatisfy { $0.1.primary && $0.1.type == "photo" })
        #expect(api.uploads[1].1.data == model.photos[1].jpegData)
        // The list stays as it was: the sheet closes right after.
        #expect(model.rows.map(\.name) == ["Hammer", "  Tape measure 5 m ", "Mystery"])
        #expect(store.locationID == Sample.workbenchID)
    }

    /// The review list is bound to the rows: changing them while it is on
    /// screen crashed SwiftUI (TestFlight 1.1.0 (13)).
    @Test func rowsDoNotChangeWhileSaving() async throws {
        let api = MockInventoryAPI()
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        model.addPhoto(photo())
        await model.analyze(with: StubAnalyzer(items: [item("Hammer"), item("Saw"), item("Drill")]), itemTypes: [], outputLanguage: "English")
        let before = model.rows
        var seen: [[PhotoIntakeModel.Row]] = []
        api.willCreateEntity = { _ in seen.append(model.rows) }

        let result = try await model.save(api: api)

        #expect(result.created == 3)
        #expect(seen.count == 3)
        #expect(seen.allSatisfy { $0 == before })
        #expect(model.rows == before)
    }

    @Test func partialFailureLeavesOnlyTheItemsNotCreated() async throws {
        let api = MockInventoryAPI()
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        model.addPhoto(photo())
        await model.analyze(
            with: StubAnalyzer(items: [item("Hammer"), item("Saw"), item("Drill"), item("Mystery")]),
            itemTypes: [],
            outputLanguage: "English"
        )
        model.rows[3].isIncluded = false
        api.willCreateEntity = { body in
            if body.name == "Drill" { throw HomeboxError.server(status: 500, message: "refused") }
        }

        await #expect(throws: PhotoIntakeSaveError.self) { try await model.save(api: api) }

        #expect(api.created.map(\.name) == ["Hammer", "Saw"])
        #expect(model.rows.map(\.name) == ["Drill", "Mystery"])
        #expect(!model.isSaving)
    }

    @Test func savingWithoutPhotos() async throws {
        let api = MockInventoryAPI()
        let model = PhotoIntakeModel(locationID: nil, lastLocation: lastLocation())
        model.addPhoto(photo())
        await model.analyze(with: StubAnalyzer(items: [item("Hammer")]), itemTypes: [], outputLanguage: "English")
        model.attachPhotos = false
        _ = try await model.save(api: api)
        #expect(api.created.count == 1)
        #expect(api.uploads.isEmpty)
    }

    @Test func demoAnalyzerSuggestsItems() async throws {
        let image = try #require(photo().cgImage)
        let items = try await DemoPhotoIntakeAnalyzer().suggestItems(in: [image], outputLanguage: "English")
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.photoIndex == 0 })
    }

    @Test func offeredOnlyWhenSwitchedOn() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        #expect(!PhotoIntake.isOffered(isDemo: true, defaults: defaults))
        defaults.set(true, forKey: PhotoIntake.enabledKey)
        #expect(PhotoIntake.isOffered(isDemo: true, defaults: defaults))
    }
}
