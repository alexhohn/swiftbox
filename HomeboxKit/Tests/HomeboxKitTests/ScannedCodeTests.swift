import Foundation
import Testing
@testable import HomeboxKit

@Suite("Scanned codes")
struct ScannedCodeTests {
    let server = URL(string: "http://homebox.local:7745")!
    let id = UUID(uuidString: "e40ce38b-b038-419f-a4d4-4cab9f9d3091")!

    @Test(arguments: [
        "http://homebox.local:7745/a/000-123",
        "http://homebox.local:7745/a/123",
        "http://HOMEBOX.local:7745/assets/000-123",
        "http://homebox.local:7745/a/000123?x=1",
    ])
    func assetLabels(_ payload: String) {
        let code = ScannedCode.parse(payload, server: server)
        #expect(code.kind == .asset(AssetID(rawValue: 123)))
        #expect(code.foreignHost == nil)
    }

    @Test func itemAndLocationLabels() {
        #expect(ScannedCode.parse("http://homebox.local:7745/item/\(id.uuidString.lowercased())", server: server).kind == .item(id))
        #expect(ScannedCode.parse("http://homebox.local:7745/location/\(id.uuidString.lowercased())", server: server).kind == .location(id))
        // Server behind a sub-path, page with a trailing segment.
        #expect(ScannedCode.parse("https://example.com/homebox/item/\(id.uuidString)/edit").kind == .item(id))
    }

    @Test func labelsFromAnotherHostAreFlagged() {
        let code = ScannedCode.parse("https://inventory.example.org/a/000-007", server: server)
        #expect(code.kind == .asset(AssetID(rawValue: 7)))
        #expect(code.foreignHost == "inventory.example.org")
        // Same host, other port.
        #expect(ScannedCode.parse("http://homebox.local:8080/a/7", server: server).foreignHost == "homebox.local")
        // Default ports match.
        #expect(ScannedCode.parse("https://h.example/a/7", server: URL(string: "https://h.example")!).foreignHost == nil)
    }

    @Test func unrelatedURL() {
        let url = URL(string: "https://www.example.com/products/42")!
        #expect(ScannedCode.parse(url.absoluteString, server: server).kind == .unsupportedURL(url))
    }

    @Test(arguments: ["000-123", "123", "000123", "#000-123", " 000-123 ", "A-000-123"])
    func typedAssetIDs(_ text: String) {
        #expect(ScannedCode.parse(text).kind == .asset(AssetID(rawValue: 123)))
    }

    @Test func invalidAssetIDs() {
        #expect(ScannedCode.parseAssetID("000-000") == nil)
        #expect(ScannedCode.parseAssetID("abc") == nil)
        #expect(ScannedCode.parseAssetID("") == nil)
        #expect(ScannedCode.parseAssetID("12-ab") == nil)
        #expect(ScannedCode.parse("tournevis").kind == .unknown("tournevis"))
    }

    @Test func retailBarcodes() {
        #expect(ScannedCode.isRetailBarcode("3017620422003")) // EAN-13
        #expect(ScannedCode.isRetailBarcode("036000291452"))  // UPC-A
        #expect(ScannedCode.isRetailBarcode("96385074"))      // EAN-8
        #expect(!ScannedCode.isRetailBarcode("3017620422004"))
        #expect(ScannedCode.parse("3017620422003").kind == .product("3017620422003"))
        // A wrong check digit typed by hand is read as an asset ID… only up to 10 digits.
        #expect(ScannedCode.parse("12345678").kind == .asset(AssetID(rawValue: 12_345_678)))
        // The scanner says it is a retail symbology: trust it.
        #expect(ScannedCode.parse("12345678", symbology: .retail).kind == .product("12345678"))
    }

    @Test func bareUUID() {
        #expect(ScannedCode.parse(id.uuidString).kind == .entity(id))
    }
}

extension APIClientTests {
    @Test func assetLookupUsesFormattedID() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 200, body: try! fixture("entities-search")) }
        let client = APIClient(serverURL: server, session: session) { "T" }
        let result = try await client.entities(assetID: AssetID(rawValue: 12))
        #expect(!result.items.isEmpty)
        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.url?.path() == "/api/v1/assets/000-012")
    }
}
