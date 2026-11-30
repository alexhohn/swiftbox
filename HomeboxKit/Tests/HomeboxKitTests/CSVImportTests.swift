import Foundation
import Testing
@testable import HomeboxKit

@Suite("CSV import preview")
struct CSVImportPreviewTests {
    private func read(_ text: String) throws(CSVImportPreview.Problem) -> CSVImportPreview {
        try CSVImportPreview.read(Data(text.utf8))
    }

    @Test func readsHomeboxExport() throws {
        let csv = """
        HB.import_ref,HB.location,HB.tags,HB.name,HB.quantity,HB.description
        ,Garage / Établi,Outils; Électrique,Perceuse,1,"Sans fil, 18 V"
        ref-2,Garage,Outils,Tournevis,4,"Ligne 1
        ligne 2"
        ,Garage / Établi,,Perceuse,1,
        """
        let preview = try read(csv)
        #expect(preview.rowCount == 3)
        #expect(preview.rowsWithImportRef == 1)
        #expect(preview.locations == ["Garage / Établi", "Garage"])
        #expect(preview.tags == ["Outils", "Électrique"])
        #expect(preview.sampleNames == ["Perceuse", "Tournevis"])
    }

    @Test func tabSeparatedWithBOMAndCRLF() throws {
        let csv = "\u{FEFF}HB.name\tHB.location\r\nVis\tGrenier\r\n"
        let preview = try read(csv)
        #expect(preview.rowCount == 1)
        #expect(preview.locations == ["Grenier"])
    }

    @Test func legacyLabelsColumn() throws {
        #expect(try read("HB.name,HB.labels\nVis,Quincaillerie\n").tags == ["Quincaillerie"])
    }

    @Test func rejectsFilesTheServerWouldRefuse() {
        #expect(throws: CSVImportPreview.Problem.unreadable) { try read("") }
        #expect(throws: CSVImportPreview.Problem.notHomeboxFormat) { try read("Name,Quantity\nVis,3\n") }
        #expect(throws: CSVImportPreview.Problem.notHomeboxFormat) { try read("just text") }
        // One column: the server cannot pick a separator and refuses it.
        #expect(throws: CSVImportPreview.Problem.notHomeboxFormat) { try read("HB.name\nVis\n") }
        #expect(throws: CSVImportPreview.Problem.noRows) { try read("HB.name,HB.location\n") }
        #expect(throws: CSVImportPreview.Problem.columnCount(row: 2, found: 1, expected: 2)) {
            try read("HB.name,HB.location\nVis,Garage\nÉcrou\n")
        }
        #expect(throws: CSVImportPreview.Problem.unreadable) { try CSVImportPreview.read(Data([0xFF, 0xFE, 0x00, 0xD8])) }
    }

    @Test func readsTheAppsOwnExportFixture() throws {
        // Captured from a disposable server (scripts/test-server.sh): the
        // export lists locations too, and imports back as is.
        let preview = try CSVImportPreview.read(try fixture("entities-export", ext: "csv"))
        #expect(preview.rowCount == 12)
        #expect(preview.rowsWithImportRef == 2)
        #expect(preview.locations == ["Garage", "Garage / Établi"])
        #expect(preview.tags == ["Outils", "Électrique"])
    }
}

extension APIClientTests {
    @Test func importCSVIsMultipartWithCSVField() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 204, contentType: "text/plain", body: Data()) }
        let client = APIClient(serverURL: server, session: session) { "TOKEN" }
        let csv = Data("HB.name\nVis\n".utf8)
        try await client.importCSV(csv, filename: "mon \"inventaire\".csv")
        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/api/v1/entities/import")
        #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let raw = try #require(body(of: request))
        let text = String(decoding: raw, as: UTF8.self)
        #expect(text.contains("name=\"csv\"; filename=\"mon inventaire.csv\""))
        #expect(raw.range(of: csv) != nil)
    }

    @Test func importCSVReportsServerError() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 500, body: Data(#"{"error":"row has 1 columns, expected 2"}"#.utf8)) }
        let client = APIClient(serverURL: server, session: session) { "TOKEN" }
        await #expect(throws: HomeboxError.self) { try await client.importCSV(Data("x".utf8)) }
    }

    @Test func statisticsDecodeAndNullListsAreEmpty() async throws {
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/groups/statistics":
                return .init(status: 200, body: Data(#"{"totalUsers":1,"totalItems":12,"totalLocations":4,"totalTags":3,"totalItemPrice":1499.5,"totalWithWarranty":2}"#.utf8))
            case "/api/v1/groups/statistics/locations":
                return .init(status: 200, body: Data(#"[{"id":"bc62163e-6101-4163-bb70-d2f9ce55af3b","name":"Garage","total":1200}]"#.utf8))
            default:
                return .init(status: 200, body: Data("null".utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session) { "TOKEN" }
        let stats = try await client.statistics()
        #expect(stats.totalItems == 12 && stats.totalItemPrice == 1499.5)
        #expect(try await client.locationTotals().map(\.name) == ["Garage"])
        #expect(try await client.tagTotals().isEmpty)
    }
}
