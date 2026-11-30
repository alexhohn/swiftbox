import Foundation
import HomeboxKit
import Testing
@testable import SwiftBox

private typealias Sample = MockInventoryAPI.Sample

@MainActor
@Suite("Labels")
struct LabelTests {
    private func makeCache() -> OfflineCache {
        OfflineCache(directory: FileManager.default.temporaryDirectory.appending(path: "SwiftBoxLabels-\(UUID().uuidString)"))
    }

    @Test func demoTemplatesAndRenderedBytesAreAvailable() async throws {
        let api = MockInventoryAPI.demo()
        let templates = try await api.labelTemplates()
        let template = try #require(templates.first)
        #expect(template.width == 50)

        let request = LabelRenderRequest(itemIds: [Sample.drillID])
        let png = try await api.renderLabelTemplate(id: template.id, request)
        #expect(png.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))
        #expect(api.labelRenders.count == 1)
        #expect(api.labelRenders.first?.1 == request)

        let pdf = try await api.renderLabelTemplate(
            id: template.id, LabelRenderRequest(itemIds: [Sample.drillID], format: .pdf)
        )
        #expect(pdf.starts(with: Data("%PDF".utf8)))
    }

    @Test func templatesAreReadFromCacheOfflineButRenderingIsNot() async throws {
        let cache = makeCache()
        let base = MockInventoryAPI.demo()
        let connectivity = ConnectivityModel(monitorNetwork: false)
        let api = CachingInventoryAPI(base: base, cache: cache, connectivity: connectivity)

        let templates = try await api.labelTemplates()
        connectivity.networkChanged(available: false)
        #expect(try await api.labelTemplates() == templates)

        let template = try #require(templates.first)
        await #expect(throws: OfflineWriteError.self) {
            _ = try await api.renderLabelTemplate(
                id: template.id, LabelRenderRequest(itemIds: [Sample.drillID])
            )
        }
        #expect(base.labelRenders.isEmpty)
    }
}
