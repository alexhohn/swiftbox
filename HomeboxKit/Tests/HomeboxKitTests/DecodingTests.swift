import Foundation
import Testing
@testable import HomeboxKit

/// Fixtures were captured from a real Homebox server (nightly, Nov 2026)
/// seeded with fictitious data. Tokens are redacted.
func fixture(_ name: String, ext: String = "json") throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    try HomeboxCoding.makeDecoder().decode(type, from: fixture(name))
}

@Suite("Decoding real server responses")
struct DecodingTests {
    @Test func status() throws {
        let status = try decode(APISummary.self, "status")
        #expect(status.health)
        #expect(status.build.version == "nightly")
        #expect(status.latest?.version == "v0.27.1")
        #expect(status.versions == nil) // documented as array, sent as null
        #expect(status.oidc?.enabled == false)
    }

    @Test func login() throws {
        let token = try decode(TokenResponse.self, "login")
        #expect(token.token.hasPrefix("Bearer "))
        #expect(token.rawToken == "REDACTED_SESSION_TOKEN")
        #expect(token.expiresAt > Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func refresh() throws {
        let token = try decode(RefreshResponse.self, "refresh")
        #expect(token.raw == "REDACTEDSESSIONTOKEN")
    }

    @Test func currentUser() throws {
        let user = try decode(Wrapped<User>.self, "users-self").item
        #expect(user.name == "Demo User")
        #expect(user.groupIds.count == 1)
        #expect(user.defaultGroupId == user.groupIds.first)
        #expect(user.oidcIssuer == nil)
    }

    @Test func entityTypes() throws {
        let types = try decode([EntityType].self, "entity-types")
        #expect(types.map(\.name).sorted() == ["Item", "Location"])
        #expect(types.filter(\.isLocation).count == 1)
    }

    @Test func tagsZeroUUIDParentIsNil() throws {
        let tags = try decode([HomeboxKit.Tag].self, "tags")
        #expect(!tags.isEmpty)
        let tools = try #require(tags.first { $0.name == "Tools" })
        #expect(tools.parentId == nil) // server sends 00000000-0000-0000-0000-000000000000
        #expect(tools.color == "#ff8800")
    }

    @Test func entitiesPage() throws {
        let page = try decode(EntityListResult.self, "entities-page")
        #expect(page.page == -1)
        #expect(page.pageSize == 5)
        #expect(page.total == page.items.count)
        let drill = try #require(page.items.first { $0.name == "Cordless drill" })
        #expect(drill.assetId == AssetID(rawValue: 3))
        #expect(drill.assetId?.description == "000-003")
        #expect(drill.parent?.name == "Shelf A")
        #expect(drill.entityType?.isLocation == false)
        #expect(drill.soldDate == nil)
        #expect(drill.tags.count == 2)
    }

    @Test func entitiesSearch() throws {
        let page = try decode(EntityListResult.self, "entities-search")
        #expect(page.items.map(\.name) == ["Cordless drill"])
    }

    @Test func tree() throws {
        let tree = try decode([TreeItem].self, "entities-tree")
        let garage = try #require(tree.first { !$0.children.isEmpty })
        #expect(garage.type == "location")
        #expect(garage.children.map(\.name) == ["Shelf A"])

        let withItems = try decode([TreeItem].self, "entities-tree-with-items")
        func all(_ items: [TreeItem]) -> [TreeItem] { items.flatMap { [$0] + all($0.children) } }
        #expect(all(withItems).contains { $0.type == "item" })
    }

    @Test func entityItem() throws {
        let entity = try decode(Entity.self, "entity-item")
        #expect(entity.name == "Cordless drill")
        #expect(entity.assetId?.description == "000-003")
        #expect(entity.purchaseDate == CalendarDay(year: 2025, month: 3, day: 14))
        #expect(entity.warrantyExpires == CalendarDay(year: 2027, month: 3, day: 14))
        #expect(entity.soldDate == nil)
        #expect(entity.purchasePrice == 129.9)
        #expect(entity.location?.name == "Shelf A")
        #expect(entity.locationId == nil)
        #expect(entity.fields.first?.textValue == "18V")
        #expect(entity.children == nil)
    }

    @Test func entityLocation() throws {
        let entity = try decode(Entity.self, "entity-location")
        #expect(entity.isLocation)
        #expect(entity.children?.isEmpty == false)
    }

    @Test func errors() throws {
        #expect(try decode(APIErrorBody.self, "error-login").error == "unauthorized")
        #expect(try decode(APIErrorBody.self, "error-unauthorized").error.contains("authorization"))
    }
}

@Suite("Primitives")
struct PrimitiveTests {
    @Test(arguments: [
        "2026-11-29T14:55:54.90907+01:00",
        "2026-11-29T13:55:54.909070123Z",
        "2026-11-29T13:55:54Z",
    ])
    func timestamps(_ string: String) throws {
        let date = try #require(HomeboxCoding.parseTimestamp(string))
        #expect(abs(date.timeIntervalSince1970 - 1_795_960_554) < 1)
    }

    @Test func assetID() {
        #expect(AssetID(string: "000-123")?.rawValue == 123)
        #expect(AssetID(string: "1234567")?.description == "123-4567")
        #expect(AssetID(string: "") == nil)
        #expect(AssetID(string: "000-000") == nil)
    }

    @Test func calendarDay() {
        #expect(CalendarDay(string: "2025-03-14")?.description == "2025-03-14")
        #expect(CalendarDay(string: "03/14/2025") == CalendarDay(year: 2025, month: 3, day: 14))
        #expect(CalendarDay(string: "2025-03-14T00:00:00Z")?.day == 14)
        #expect(CalendarDay(string: "nope") == nil)
    }

    @Test func bearerStripping() {
        #expect(AuthToken.stripBearer("Bearer ABC") == "ABC")
        #expect(AuthToken.stripBearer("bearer  ABC ") == "ABC")
        #expect(AuthToken.stripBearer("ABC") == "ABC")
    }

    @Test func serverURLNormalization() throws {
        #expect(try APIClient.normalizeServerURL("nas.local:7745/").absoluteString == "http://nas.local:7745")
        #expect(try APIClient.normalizeServerURL(" https://hb.example.com ").absoluteString == "https://hb.example.com")
        #expect(throws: HomeboxError.self) { try APIClient.normalizeServerURL("ftp://x") }
        #expect(throws: HomeboxError.self) { try APIClient.normalizeServerURL("") }

        let base = { (s: String) in APIClient.apiBase(for: URL(string: s)!).absoluteString }
        #expect(base("http://h:7745") == "http://h:7745/api")
        #expect(base("http://h:7745/api") == "http://h:7745/api")
        #expect(base("http://h/homebox/") == "http://h/homebox/api")
        #expect(base("http://h/api/v1") == "http://h/api")
    }
}

@Suite("Decoding attachments")
struct AttachmentDecodingTests {
    @Test func entityWithPhoto() throws {
        let entity = try decode(Entity.self, "entity-with-photo")
        let photo = try #require(entity.attachments.first)
        #expect(photo.type == "photo")
        #expect(photo.primary)
        #expect(photo.mimeType == "image/png")
        #expect(entity.imageId == photo.id)
        #expect(entity.thumbnailId == nil) // only list summaries carry thumbnailId
    }
}
