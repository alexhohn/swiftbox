import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample
private typealias Demo = MockInventoryAPI.DemoText

@MainActor
@Suite("Tags")
struct TagTests {
    private func loaded() async throws -> (MockInventoryAPI, InventoryStore) {
        let api = MockInventoryAPI()
        let store = InventoryStore()
        try await store.load(api: api)
        return (api, store)
    }

    @Test func createOnTheFlyReusesExistingNames() async throws {
        let (api, store) = try await loaded()
        let existing = try await store.createTag(name: "  \(Demo.tools.lowercased()) ", api: api)
        #expect(existing.id == Sample.toolsTag.id) // the demo "Tools" tag already exists
        let created = try await store.createTag(name: "Électricité", color: "#2563EB", api: api)
        #expect(store.tags.contains { $0.id == created.id })
        #expect(created.color == "#2563EB")
        #expect(api.tagList.count == 3)
        await #expect(throws: TagNameRequired.self) { _ = try await store.createTag(name: "   ", api: api) }
    }

    @Test func renameAndRecolor() async throws {
        let (api, store) = try await loaded()
        let before = store.revision
        let updated = try await store.updateTag(Sample.warrantyTag, name: "Garantie", color: "", api: api)
        #expect(updated.name == "Garantie")
        #expect(updated.color == "")
        #expect(store.tag(Sample.warrantyTag.id)?.name == "Garantie")
        #expect(store.revision > before)
    }

    @Test func deleteRemovesTagEverywhere() async throws {
        let (api, store) = try await loaded()
        try await store.deleteTag(Sample.toolsTag, api: api)
        #expect(api.deletedTags == [Sample.toolsTag.id])
        #expect(store.tag(Sample.toolsTag.id) == nil)
        let drill = try await api.entity(id: Sample.drillID)
        #expect(!drill.tags.contains { $0.id == Sample.toolsTag.id })
    }

    @Test func failedDeleteKeepsTheTag() async throws {
        let (api, store) = try await loaded()
        api.error = HomeboxError.server(status: 500, message: nil)
        await #expect(throws: HomeboxError.self) { try await store.deleteTag(Sample.toolsTag, api: api) }
        #expect(store.tag(Sample.toolsTag.id) != nil)
    }

    @Test func filterByTag() async throws {
        let (api, _) = try await loaded()
        let model = ItemListModel()
        try await model.reload(api: api, filter: .init(tagIDs: [Sample.warrantyTag.id]))
        #expect(model.items.map(\.name) == [Demo.drill])
        #expect(api.queries.last?.tagIDs == [Sample.warrantyTag.id])
        try await model.reload(api: api, filter: .init(tagIDs: [Sample.toolsTag.id]))
        #expect(Set(model.items.map(\.name)) == [Demo.drill, Demo.screwsBox])
    }

    @Test func searchMatchesTagNames() async throws {
        let (api, store) = try await loaded()
        let model = ItemListModel()
        try await model.reload(api: api, filter: .init(search: Demo.underWarranty.lowercased()))
        #expect(model.items.map(\.name) == [Demo.drill])
        // Suggestions turn the text into a tag filter, prefix matches first.
        #expect(TagSearch.suggestions(for: String(Demo.underWarranty.prefix(3)), in: store.tags).map(\.name) == [Demo.underWarranty])
        #expect(TagSearch.suggestions(for: String(Demo.tools.prefix(3)).lowercased(), in: store.tags).first?.name == Demo.tools)
        #expect(TagSearch.suggestions(for: " ", in: store.tags).isEmpty)
    }

    @Test func editorAssociatesAndDissociatesTags() async throws {
        let (api, store) = try await loaded()
        let created = try await store.createTag(name: "Prêté", api: api)
        let drill = try await api.entity(id: Sample.drillID)
        let model = ItemEditorModel(mode: .edit(drill), lastLocation: LastLocationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        model.tagIDs.remove(Sample.warrantyTag.id)
        model.tagIDs.insert(created.id)
        _ = try await model.save(api: api)
        let sent = try #require(api.updates.last)
        #expect(Set(sent.tagIds) == [Sample.toolsTag.id, created.id])
    }
}
