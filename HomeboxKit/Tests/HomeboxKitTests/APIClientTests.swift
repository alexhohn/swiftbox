import Foundation
import Testing
@testable import HomeboxKit

/// Serves canned responses; requests are recorded for assertions.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        var status: Int
        var contentType: String = "application/json"
        var body: Data
        var url: URL? = nil
    }

    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> Stub)?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let stub = Self.lock.withLock {
            Self.requests.append(request)
            return Self.handler?(request)
        }
        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let response = HTTPURLResponse(
            url: stub.url ?? request.url!, statusCode: stub.status, httpVersion: nil,
            headerFields: ["Content-Type": stub.contentType]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func session(_ handler: @escaping @Sendable (URLRequest) -> Stub) -> URLSession {
        lock.withLock {
            self.handler = handler
            requests = []
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }
}

func body(of request: URLRequest) -> Data? {
    if let data = request.httpBody { return data }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open(); defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let n = stream.read(&buffer, maxLength: buffer.count)
        if n <= 0 { break }
        data.append(buffer, count: n)
    }
    return data
}

@Suite("APIClient & AuthService", .serialized)
struct APIClientTests {
    let server = URL(string: "http://homebox.test:7745")!
    let id = UUID(uuidString: "E40CE38B-B038-419F-A4D4-4CAB9F9D3091")!
    let groupID = UUID(uuidString: "9C97872A-3C87-44CB-89B3-9F3449FBD4C5")!

    @Test func loginStoresRawTokenAndAuthenticatesRequests() async throws {
        let session = MockURLProtocol.session { request in
            switch request.url!.path() {
            case "/api/v1/status": return .init(status: 200, body: try! fixture("status"))
            case "/api/v1/users/login": return .init(status: 200, body: try! fixture("login"))
            case "/api/v1/entities": return .init(status: 200, body: try! fixture("entities-search"))
            default: return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let store = InMemoryTokenStore()
        let auth = AuthService(store: store, urlSession: session)
        try await auth.login(serverURL: server, username: "demo@example.com", password: "secret")

        let saved = try #require(try store.load())
        #expect(saved.token == "REDACTED_SESSION_TOKEN") // no "Bearer " prefix
        #expect(saved.attachmentToken == "REDACTED_ATTACHMENT_TOKEN")

        let client = try await auth.makeClient()
        let result = try await client.entities(EntityQuery(search: "drill", pageSize: 5))
        #expect(result.items.count == 1)

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let loginRequest = try #require(requests.first { $0.url?.path() == "/api/v1/users/login" })
        let loginBody = try JSONDecoder().decode(LoginForm.self, from: #require(body(of: loginRequest)))
        #expect(loginBody.stayLoggedIn)
        #expect(loginRequest.value(forHTTPHeaderField: "Authorization") == nil)

        let listRequest = try #require(requests.last)
        #expect(listRequest.value(forHTTPHeaderField: "Authorization") == "Bearer REDACTED_SESSION_TOKEN")
        let query = URLComponents(url: listRequest.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "q", value: "drill")))
        #expect(query.contains(URLQueryItem(name: "pageSize", value: "5")))
    }

    @Test func badCredentialsAreUnauthorized() async throws {
        let session = MockURLProtocol.session { request in
            request.url!.path() == "/api/v1/status"
                ? .init(status: 200, body: try! fixture("status"))
                : .init(status: 401, body: try! fixture("error-login"))
        }
        let auth = AuthService(store: InMemoryTokenStore(), urlSession: session)
        await #expect(throws: HomeboxError.unauthorized(message: "unauthorized")) {
            try await auth.login(serverURL: server, username: "x", password: "y")
        }
        #expect(await auth.isLoggedIn == false)
    }

    /// Umbrel (and similar proxies) redirect unauthenticated API calls to an HTML login page.
    @Test func htmlLoginPageIsDetected() async throws {
        let session = MockURLProtocol.session { _ in
            .init(status: 200, contentType: "text/html; charset=utf-8", body: Data("<html></html>".utf8),
                  url: URL(string: "http://nas.local:2000/app-auth?app=homebox"))
        }
        let client = APIClient(serverURL: URL(string: "http://nas.local:7745")!, session: session)
        do {
            _ = try await client.status()
            Issue.record("expected an error")
        } catch let HomeboxError.notHomeboxAPI(_, _, finalURL) {
            #expect(finalURL?.host() == "nas.local")
            #expect(finalURL?.port == 2000)
        }
    }

    @Test func refreshReplacesTokenWhenCloseToExpiry() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 200, body: try! fixture("refresh")) }
        let store = InMemoryTokenStore(StoredSession(
            serverURL: server, token: "Bearer OLD", attachmentToken: "A", expiresAt: Date().addingTimeInterval(60)
        ))
        let auth = AuthService(store: store, urlSession: session)
        let refreshed = try #require(try await auth.refreshIfNeeded())
        #expect(refreshed.token == "REDACTEDSESSIONTOKEN")
        #expect(try store.load()?.token == "REDACTEDSESSIONTOKEN")
        let sent = MockURLProtocol.lock.withLock { MockURLProtocol.requests.last }
        #expect(sent?.value(forHTTPHeaderField: "Authorization") == "Bearer OLD")
    }

    @Test func attachmentURLUsesAccessToken() {
        let client = APIClient(serverURL: server)
        let id = UUID(uuidString: "E40CE38B-B038-419F-A4D4-4CAB9F9D3091")!
        let url = client.attachmentURL(entityID: id, attachmentID: id, attachmentToken: "TOK")
        #expect(url.absoluteString == "http://homebox.test:7745/api/v1/entities/e40ce38b-b038-419f-a4d4-4cab9f9d3091/attachments/e40ce38b-b038-419f-a4d4-4cab9f9d3091?access_token=TOK")
    }

    @Test func deleteEntityUsesDeleteAndAccepts204() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 204, body: Data()) }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)
        let id = UUID(uuidString: "E40CE38B-B038-419F-A4D4-4CAB9F9D3091")!

        try await client.deleteEntity(id: id)

        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path() == "/api/v1/entities/e40ce38b-b038-419f-a4d4-4cab9f9d3091")
    }

    @Test func duplicateEntitySendsEveryOption() async throws {
        let id = UUID(uuidString: "E40CE38B-B038-419F-A4D4-4CAB9F9D3091")!
        let path = "/api/v1/entities/e40ce38b-b038-419f-a4d4-4cab9f9d3091/duplicate"
        let session = MockURLProtocol.session { request in
            request.url?.path() == path
                ? .init(status: 201, body: try! fixture("entity-item"))
                : .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)
        let options = DuplicateOptions(
            copyMaintenance: true, copyAttachments: false, copyCustomFields: true, copyPrefix: "Copie "
        )

        let copy = try await client.duplicateEntity(id: id, options: options)
        #expect(copy.id == UUID(uuidString: "e40ce38b-b038-419f-a4d4-4cab9f9d3091"))

        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == path)
        let sent = try #require(body(of: request))
        #expect(try JSONDecoder().decode(DuplicateOptions.self, from: sent) == options)
    }

    @Test func entityPathDecodesRootFirst() async throws {
        let session = MockURLProtocol.session { _ in
            .init(status: 200, body: Data(#"""
            [
              {"id":"bc62163e-6101-4163-bb70-d2f9ce55af3b","name":"Shelf A","type":"location"},
              {"id":"e40ce38b-b038-419f-a4d4-4cab9f9d3091","name":"Cordless drill","type":"item"}
            ]
            """#.utf8))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)
        let id = UUID(uuidString: "E40CE38B-B038-419F-A4D4-4CAB9F9D3091")!

        let path = try await client.entityPath(id: id)
        #expect(path.map(\.name) == ["Shelf A", "Cordless drill"])
        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.url?.path() == "/api/v1/entities/e40ce38b-b038-419f-a4d4-4cab9f9d3091/path")
    }

    @Test func customFieldEndpointsUseTheRightPaths() async throws {
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/entities/fields":
                return .init(status: 200, body: Data(#"["Tension","Batteries"]"#.utf8))
            case "/api/v1/entities/fields/values":
                return .init(status: 200, body: Data(#"["18 V","12 V"]"#.utf8))
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        #expect(try await client.customFieldNames() == ["Tension", "Batteries"])
        #expect(try await client.customFieldValues(field: "Tension") == ["18 V", "12 V"])

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let valuesRequest = try #require(requests.last)
        let query = URLComponents(url: valuesRequest.url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(URLQueryItem(name: "field", value: "Tension")))
    }

    @Test func labelEndpointsDecodeTemplatesPresetsAndFormats() async throws {
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/label-templates":
                return .init(status: 200, body: Data(#"""
                [{"id":"3F2B67E0-2B7C-4E73-9C4D-7C4D0E2B8B11","name":"50 × 25",
                  "description":"Brother","width":50,"height":25,"preset":"brother_dk2205",
                  "isShared":true,"isOwner":false,
                  "createdAt":"2026-11-29T14:55:54.912792+01:00",
                  "updatedAt":"2026-11-29T14:55:54.915693+01:00"}]
                """#.utf8))
            case "/api/v1/label-templates/presets":
                return .init(status: 200, body: Data(#"""
                [{"key":"brother_dk2205","name":"DK-2205","brand":"Brother",
                  "description":"Continuous tape","width":62,"height":100,
                  "continuous":true,"twoColor":false}]
                """#.utf8))
            case "/api/v1/label-templates/barcode-formats":
                return .init(status: 200, body: Data(#"""
                [{"format":"qr","name":"QR Code","description":"Any content",
                  "is2D":true,"maxLength":0,"contentType":"any"}]
                """#.utf8))
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        let templates = try await client.labelTemplates()
        #expect(templates.count == 1)
        #expect(templates.first?.name == "50 × 25")
        #expect(templates.first?.isShared == true)
        let presets = try await client.labelPresets()
        #expect(presets.first?.key == "brother_dk2205")
        let formats = try await client.barcodeFormats()
        #expect(formats.first?.format == "qr")
    }

    @Test func labelPreviewAndRenderReturnBytes() async throws {
        let templateID = UUID(uuidString: "3F2B67E0-2B7C-4E73-9C4D-7C4D0E2B8B11")!
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let pdf = Data("%PDF-1.4\n".utf8)
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/label-templates/\(templateID.uuidString.lowercased())/preview":
                return .init(status: 200, contentType: "image/png", body: png)
            case "/api/v1/label-templates/\(templateID.uuidString.lowercased())/render":
                return .init(status: 200, contentType: "application/pdf", body: pdf)
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        #expect(try await client.previewLabelTemplate(id: templateID) == png)
        let request = LabelRenderRequest(itemIds: [id], format: .pdf, pageSize: "A4", skipLabels: 2)
        #expect(try await client.renderLabelTemplate(id: templateID, request) == pdf)

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let previewRequest = try #require(requests.first { $0.url?.path().hasSuffix("/preview") == true })
        #expect(previewRequest.value(forHTTPHeaderField: "Accept") == "image/png")
        let renderRequest = try #require(requests.first { $0.url?.path().hasSuffix("/render") == true })
        #expect(renderRequest.value(forHTTPHeaderField: "Accept") == "application/pdf")
        #expect(renderRequest.httpMethod == "POST")
        let sent = try #require(body(of: renderRequest))
        #expect(try JSONDecoder().decode(LabelRenderRequest.self, from: sent) == request)
    }

    @Test func legacyLabelImageUsesTheItemRoute() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 200, contentType: "image/png", body: Data("PNG".utf8)) }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        #expect(try await client.labelImage(entityID: id) == Data("PNG".utf8))
        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.url?.path() == "/api/v1/labelmaker/item/\(id.uuidString.lowercased())")
        #expect(request.value(forHTTPHeaderField: "Accept") == "image/png")
    }

    @Test func groupMembersAndInvitationsUseTheExpectedRoutes() async throws {
        let invitationID = UUID(uuidString: "9D8F2B27-14F1-4F5D-9E74-28365B5D48B7")!
        let memberID = UUID(uuidString: "A716B5E5-D3BA-4258-9A19-C4CF18203E46")!
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/groups/members":
                return .init(status: 200, body: Data(#"""
                [{"id":"A716B5E5-D3BA-4258-9A19-C4CF18203E46","name":"Al","email":"al@example.com"}]
                """#.utf8))
            case "/api/v1/groups/invitations":
                if request.httpMethod == "POST" {
                    return .init(status: 201, body: Data(#"""
                    {"id":"9D8F2B27-14F1-4F5D-9E74-28365B5D48B7","token":"secret-token",
                     "expiresAt":"2026-12-01T00:00:00Z","uses":3}
                    """#.utf8))
                }
                return .init(status: 200, body: Data("[]".utf8))
            case "/api/v1/groups/invitations/secret-token":
                return .init(status: 200, body: Data(#"""
                {"id":"9D8F2B27-14F1-4F5D-9E74-28365B5D48B7","name":"Family"}
                """#.utf8))
            case "/api/v1/groups/invitations/\(invitationID.uuidString.lowercased())":
                return .init(status: 204, body: Data())
            case "/api/v1/groups/members/\(memberID.uuidString.lowercased())":
                return .init(status: 204, body: Data())
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        let members = try await client.groupMembers()
        #expect(members.first?.name == "Al")
        let invitation = try await client.createGroupInvitation(GroupInvitationCreation(uses: 3))
        #expect(invitation.token == "secret-token")
        #expect(try await client.groupInvitations().isEmpty)
        let accepted = try await client.acceptGroupInvitation(token: "secret-token")
        #expect(accepted.name == "Family")
        try await client.deleteGroupInvitation(id: invitationID)
        try await client.removeGroupMember(id: memberID)

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let create = try #require(requests.first { $0.url?.path() == "/api/v1/groups/invitations" && $0.httpMethod == "POST" })
        #expect(try JSONDecoder().decode(GroupInvitationCreation.self, from: #require(body(of: create))) == GroupInvitationCreation(uses: 3))
        #expect(requests.first { $0.url?.path() == "/api/v1/groups/invitations/\(invitationID.uuidString.lowercased())" }?.httpMethod == "DELETE")
        #expect(requests.first { $0.url?.path() == "/api/v1/groups/members/\(memberID.uuidString.lowercased())" }?.httpMethod == "DELETE")
    }

    @Test func itemTemplatesCreateItemsFromTheTemplateRoute() async throws {
        let templateID = UUID(uuidString: "3D07D5BF-5BDF-4E61-9E3C-4880C7C13A8F")!
        let locationID = UUID(uuidString: "B1F7B295-2E6D-4F0E-AB4C-72E6D38AAE6B")!
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/templates":
                return .init(status: 200, body: Data(#"""
                [{"id":"3D07D5BF-5BDF-4E61-9E3C-4880C7C13A8F","name":"Tool","description":"",
                  "createdAt":"2026-11-29T14:55:54Z","updatedAt":"2026-11-29T14:55:54Z"}]
                """#.utf8))
            case "/api/v1/templates/\(templateID.uuidString.lowercased())":
                return .init(status: 200, body: Data(#"""
                {"id":"3D07D5BF-5BDF-4E61-9E3C-4880C7C13A8F","name":"Tool","description":"A drill",
                 "notes":"","defaultName":"Drill","defaultDescription":"Cordless","defaultManufacturer":"Bosch",
                 "defaultModelNumber":"GBH","defaultQuantity":2,
                 "defaultLocation":{"id":"B1F7B295-2E6D-4F0E-AB4C-72E6D38AAE6B","name":"Garage"},
                 "defaultTags":[],"defaultWarrantyDetails":"","defaultInsured":false,
                 "defaultLifetimeWarranty":false,"fields":[],"includePurchaseFields":false,
                 "includeSoldFields":false,"includeWarrantyFields":false,
                 "createdAt":"2026-11-29T14:55:54Z","updatedAt":"2026-11-29T14:55:54Z"}
                """#.utf8))
            case "/api/v1/templates/\(templateID.uuidString.lowercased())/create-item":
                return .init(status: 201, body: try! fixture("entity-item"))
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        let templates = try await client.itemTemplates()
        #expect(templates.first?.name == "Tool")
        let template = try await client.itemTemplate(id: templateID)
        #expect(template.defaultManufacturer == "Bosch")
        #expect(template.defaultLocation?.name == "Garage")
        let creation = TemplateItemCreation(name: "New drill", parentId: id, locationId: locationID)
        _ = try await client.createItem(from: templateID, creation: creation)
        let request = try #require(MockURLProtocol.lock.withLock { MockURLProtocol.requests.last })
        #expect(request.url?.path() == "/api/v1/templates/\(templateID.uuidString.lowercased())/create-item")
        #expect(try JSONDecoder().decode(TemplateItemCreation.self, from: #require(body(of: request))) == creation)
    }

    @Test func productSearchAndQRCodeUseTheirQueryParameters() async throws {
        let session = MockURLProtocol.session { request in
            switch request.url?.path() {
            case "/api/v1/products/search-from-barcode":
                return .init(status: 200, body: Data(#"""
                [{"barcode":"3600522058124","imageURL":"","item":{"name":"Shampoing","quantity":1,
                  "description":"Flacon 250 ml","parentId":null,"tagIds":[]},"manufacturer":"L'Oréal",
                  "modelNumber":"","notes":"","search_engine_name":"openbeautyfacts.org"}]
                """#.utf8))
            case "/api/v1/qrcode":
                return .init(status: 200, contentType: "image/jpeg", body: Data([0xFF, 0xD8, 0xFF]))
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        let products = try await client.productSearch(barcode: "3600522058124")
        #expect(products.first?.item.name == "Shampoing")
        #expect(products.first?.searchEngineName == "openbeautyfacts.org")
        let qr = try await client.qrcode(data: "http://homebox.test:7745/item/\(id.uuidString)")
        #expect(qr.starts(with: Data([0xFF, 0xD8, 0xFF])))
        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        #expect(requests.first?.url?.query() == "productEAN=3600522058124")
        #expect(requests.last?.value(forHTTPHeaderField: "Accept") == "image/jpeg")
    }

    @Test func anUnknownBarcodeIsAnEmptyListNotAnError() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 204, body: Data()) }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)
        #expect(try await client.productSearch(barcode: "0000000000000").isEmpty)
    }

    @Test func entityTypesNotifiersAndExportsUseTheDocumentedRoutes() async throws {
        let typeID = UUID(uuidString: "18F4C659-4C4E-4CE1-8E11-3BD9DA7D0F2A")!
        let notifierID = UUID(uuidString: "D17C7E97-22E3-4B46-8A08-3BD2F0E5F6C1")!
        let jobID = UUID(uuidString: "7B2A5C50-9F7E-4D20-8B4A-640F4E9F2D33")!
        let session = MockURLProtocol.session { request in
            let path = request.url?.path() ?? ""
            let method = request.httpMethod ?? "GET"
            switch (path, method) {
            case ("/api/v1/entity-types", "POST"):
                return .init(status: 201, body: Data(#"""
                {"id":"18F4C659-4C4E-4CE1-8E11-3BD9DA7D0F2A","name":"Consommable","description":"",
                 "isLocation":false,"icon":"package","createdAt":"2026-11-29T14:55:54Z",
                 "updatedAt":"2026-11-29T14:55:54Z"}
                """#.utf8))
            case ("/api/v1/entity-types/\(typeID.uuidString.lowercased())", "PUT"):
                return .init(status: 200, body: Data(#"""
                {"id":"18F4C659-4C4E-4CE1-8E11-3BD9DA7D0F2A","name":"Fourniture","description":"",
                 "isLocation":false,"icon":"package","createdAt":"2026-11-29T14:55:54Z",
                 "updatedAt":"2026-11-29T14:55:54Z"}
                """#.utf8))
            case ("/api/v1/entity-types/\(typeID.uuidString.lowercased())", "DELETE"):
                return .init(status: 204, body: Data())
            case ("/api/v1/notifiers", "GET"):
                return .init(status: 200, body: Data(#"""
                [{"id":"D17C7E97-22E3-4B46-8A08-3BD2F0E5F6C1","name":"Home Assistant",
                  "url":"http://homeassistant.test/api/webhook","isActive":true,
                  "createdAt":"2026-11-29T14:55:54Z","updatedAt":"2026-11-29T14:55:54Z"}]
                """#.utf8))
            case ("/api/v1/notifiers/\(notifierID.uuidString.lowercased())", "PUT"):
                return .init(status: 200, body: Data(#"""
                {"id":"D17C7E97-22E3-4B46-8A08-3BD2F0E5F6C1","name":"Alert","url":"http://a.test",
                 "isActive":false,"createdAt":"2026-11-29T14:55:54Z","updatedAt":"2026-11-29T14:55:54Z"}
                """#.utf8))
            case ("/api/v1/notifiers/\(notifierID.uuidString.lowercased())", "DELETE"),
                 ("/api/v1/notifiers/test", "POST"):
                return .init(status: 204, body: Data())
            case ("/api/v1/group/exports", "GET"):
                return .init(status: 200, body: Data(#"""
                {"items":[{"id":"7B2A5C50-9F7E-4D20-8B4A-640F4E9F2D33","kind":"export",
                  "status":"completed","progress":100,"createdAt":"2026-11-29T14:55:54Z",
                  "updatedAt":"2026-11-29T14:55:54Z"}]}
                """#.utf8))
            case ("/api/v1/group/exports", "POST"), ("/api/v1/group/import", "POST"):
                return .init(status: 202, body: Data(#"""
                {"id":"7B2A5C50-9F7E-4D20-8B4A-640F4E9F2D33","kind":"export","status":"pending",
                 "progress":0,"createdAt":"2026-11-29T14:55:54Z","updatedAt":"2026-11-29T14:55:54Z"}
                """#.utf8))
            case ("/api/v1/group/exports/\(jobID.uuidString.lowercased())", "GET"):
                return .init(status: 200, body: Data(#"""
                {"id":"7B2A5C50-9F7E-4D20-8B4A-640F4E9F2D33","kind":"export","status":"completed",
                 "progress":100,"createdAt":"2026-11-29T14:55:54Z","updatedAt":"2026-11-29T14:55:54Z"}
                """#.utf8))
            case ("/api/v1/group/exports/\(jobID.uuidString.lowercased())", "DELETE"):
                return .init(status: 204, body: Data())
            case ("/api/v1/group/exports/\(jobID.uuidString.lowercased())/download", "GET"):
                return .init(status: 200, contentType: "application/zip", body: Data("PK".utf8))
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)

        let createdType = try await client.createEntityType(EntityTypeCreate(name: "Consommable", icon: "package"))
        #expect(createdType.name == "Consommable")
        let updatedType = try await client.updateEntityType(EntityTypeUpdate(id: typeID, name: "Fourniture", isLocation: false, icon: "package"))
        #expect(updatedType.name == "Fourniture")
        try await client.deleteEntityType(id: typeID)

        let notifiers = try await client.notifiers()
        #expect(notifiers.first?.name == "Home Assistant")
        let notifier = try #require(notifiers.first)
        _ = try await client.updateNotifier(id: notifier.id, NotifierUpdate(notifier: notifier))
        try await client.testNotifier(url: "http://a.test/hook?x=1")
        try await client.deleteNotifier(id: notifier.id)

        let jobs = try await client.collectionExports()
        #expect(jobs.first?.isFinished == true)
        _ = try await client.startCollectionExport()
        #expect(try await client.collectionExport(id: jobID).status == "completed")
        #expect(try await client.downloadCollectionExport(id: jobID) == Data("PK".utf8))
        _ = try await client.importCollectionZip(Data("PK".utf8))
        try await client.deleteCollectionExport(id: jobID)

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let test = try #require(requests.first { $0.url?.path() == "/api/v1/notifiers/test" })
        #expect(test.url?.query() == nil)
        let testBody = try #require(body(of: test))
        #expect(try JSONDecoder().decode([String: String].self, from: testBody)["url"] == "generic+http://a.test/hook?x=1")
        let zip = try #require(requests.first { $0.url?.path() == "/api/v1/group/import" })
        #expect(zip.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let zipBody = try #require(body(of: zip))
        #expect(String(decoding: zipBody, as: UTF8.self).contains("name=\"file\""))
    }

    @Test func plainWebhookURLsAreWrappedForShoutrrr() {
        #expect(NotifierURL.normalized(" https://webhook.site/563ae956 ") == "generic+https://webhook.site/563ae956")
        #expect(NotifierURL.normalized("http://nas.local/hook") == "generic+http://nas.local/hook")
        #expect(NotifierURL.normalized("generic+https://example.com/hook") == "generic+https://example.com/hook")
        #expect(NotifierURL.normalized("discord://webhook_id/token") == "discord://webhook_id/token")
    }
    private func day(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string)!
    }

    @Test func profileAndSecurityUseTheRegisteredRoutes() async throws {
        let session = MockURLProtocol.session { request in
            switch (request.httpMethod!, request.url!.path()) {
            case ("PUT", "/api/v1/users/self"):
                return .init(status: 200, body: Data(#"{"item":{"id":"E40CE38B-B038-419F-A4D4-4CAB9F9D3091","name":"Al","email":"al@example.com","isSuperuser":false,"defaultGroupId":"9C97872A-3C87-44CB-89B3-9F3449FBD4C5","groupIds":[]}}"#.utf8))
            case ("PUT", "/api/v1/users/self/change-password"):
                return .init(status: 204, body: Data())
            case ("POST", "/api/v1/users/logout/all"):
                return .init(status: 204, body: Data())
            case ("GET", "/api/v1/users/self/api-keys"):
                return .init(status: 200, body: Data(#"[{"id":"9C97872A-3C87-44CB-89B3-9F3449FBD4C5","userId":"E40CE38B-B038-419F-A4D4-4CAB9F9D3091","name":"iPhone","createdAt":"2026-11-30T10:00:00Z","expiresAt":null,"lastUsedAt":null}]"#.utf8))
            case ("POST", "/api/v1/users/self/api-keys"):
                return .init(status: 201, body: Data(#"{"id":"9C97872A-3C87-44CB-89B3-9F3449FBD4C5","userId":"E40CE38B-B038-419F-A4D4-4CAB9F9D3091","name":"Shortcut","createdAt":"2026-11-30T10:00:00Z","expiresAt":null,"lastUsedAt":null,"token":"hbapi_secret"}"#.utf8))
            case ("DELETE", "/api/v1/users/self/api-keys/9c97872a-3c87-44cb-89b3-9f3449fbd4c5"):
                return .init(status: 204, body: Data())
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let api = APIClient(serverURL: server, session: session, retryPolicy: .none, tokenProvider: { "token" })

        let updated = try await api.updateProfile(UserProfileUpdate(name: "Al", email: "al@example.com"))
        #expect(updated.name == "Al")
        try await api.changePassword(PasswordChange(current: "old", new: "new"))
        try await api.logoutAllSessions()
        let keys = try await api.apiKeys()
        #expect(keys.first?.name == "iPhone")
        let created = try await api.createAPIKey(APIKeyCreation(name: "Shortcut"))
        #expect(created.token == "hbapi_secret")
        #expect(created.metadata.id == groupID)
        try await api.deleteAPIKey(id: groupID)

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let profile = try #require(requests.first { $0.url?.path() == "/api/v1/users/self" && $0.httpMethod == "PUT" })
        let profileJSON = try #require(body(of: profile))
        #expect(try JSONDecoder().decode(UserProfileUpdate.self, from: profileJSON).email == "al@example.com")

        let password = try #require(requests.first { $0.url?.path().contains("change-password") == true })
        let passwordJSON = try #require(body(of: password))
        #expect(try JSONDecoder().decode(PasswordChange.self, from: passwordJSON).current == "old")
        #expect(requests.contains { $0.url?.path() == "/api/v1/users/logout/all" && $0.httpMethod == "POST" })
        #expect(requests.contains { $0.url?.path().contains("api-keys/") == true && $0.httpMethod == "DELETE" })
    }

    @Test func collectionManagementRequestsAreScopedByTenant() async throws {
        let session = MockURLProtocol.session { request in
            let group = #"{"id":"9C97872A-3C87-44CB-89B3-9F3449FBD4C5","name":"Maison","currency":"CHF"}"#
            switch (request.httpMethod!, request.url!.path()) {
            case ("GET", "/api/v1/currencies"):
                return .init(status: 200, body: Data(#"[{"name":"Swiss Franc","code":"CHF","local":"Swiss Franc","symbol":"CHF","decimals":2}]"#.utf8))
            case ("PUT", "/api/v1/groups"):
                return .init(status: 200, body: Data(group.utf8))
            case ("POST", "/api/v1/groups"):
                return .init(status: 201, body: Data(group.utf8))
            case ("DELETE", "/api/v1/groups"):
                return .init(status: 204, body: Data())
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let api = APIClient(serverURL: server, session: session, retryPolicy: .none,
                            tenantID: groupID, tokenProvider: { "token" })

        let currencies = try await api.currencies()
        #expect(currencies.first?.code == "CHF")
        let renamed = try await api.updateGroup(GroupUpdate(name: "Maison", currency: "CHF"))
        #expect(renamed.name == "Maison")
        let created = try await api.createGroup(GroupCreation(name: "Atelier"))
        #expect(created.id == groupID)
        try await api.deleteGroup()

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Tenant") == groupID.uuidString.lowercased() })
        let update = try #require(requests.first { $0.httpMethod == "PUT" && $0.url?.path() == "/api/v1/groups" })
        #expect(try JSONDecoder().decode(GroupUpdate.self, from: #require(body(of: update))).currency == "CHF")
        let creation = try #require(requests.first { $0.httpMethod == "POST" && $0.url?.path() == "/api/v1/groups" })
        #expect(try JSONDecoder().decode(GroupCreation.self, from: #require(body(of: creation))).name == "Atelier")
    }

    @Test func purchaseHistoryAndBillOfMaterialsAreFetched() async throws {
        let session = MockURLProtocol.session { request in
            switch request.url!.path() {
            case "/api/v1/groups/statistics/purchase-price":
                let json = #"{"valueAtStart":10,"valueAtEnd":25,"start":"2026-11-01T00:00:00Z","end":"2026-11-30T00:00:00Z","entries":[{"date":"2026-11-02T00:00:00Z","value":15,"name":"Nov 2"}]}"#
                return .init(status: 200, body: Data(json.utf8))
            case "/api/v1/reporting/bill-of-materials":
                return .init(status: 200, contentType: "text/csv", body: Data("name,quantity\nDrill,1\n".utf8))
            default:
                return .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
            }
        }
        let api = APIClient(serverURL: server, session: session, retryPolicy: .none, tokenProvider: { "token" })
        let start = day("2025-12-01T00:00:00Z")
        let end = day("2026-01-01T00:00:00Z")
        let history = try await api.purchasePriceHistory(from: start, to: end)
        #expect(history.valueAtEnd == 25)
        #expect(history.entries.first?.name == "Nov 2")
        let csv = try await api.billOfMaterials()
        #expect(String(data: csv, encoding: .utf8)?.contains("Drill") == true)

        let requests = MockURLProtocol.lock.withLock { MockURLProtocol.requests }
        let historyRequest = try #require(requests.first { $0.url?.path().contains("purchase-price") == true })
        let query = try #require(URLComponents(url: historyRequest.url!, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.contains(URLQueryItem(name: "start", value: "2025-12-01")))
        #expect(query.contains(URLQueryItem(name: "end", value: "2026-01-01")))
    }

}

@Suite("Keychain")
struct KeychainTests {
    @Test func roundTrip() throws {
        let store = KeychainTokenStore(service: "app.homebox.ios.tests", account: UUID().uuidString)
        defer { try? store.clear() }
        let session = StoredSession(serverURL: URL(string: "http://h")!, token: "Bearer T", attachmentToken: "A", expiresAt: .now)
        do {
            try store.save(session)
        } catch let error as KeychainError where error.status == errSecMissingEntitlement || error.status == -25308 {
            return // keychain unavailable in this environment (CI, no login session)
        }
        #expect(try store.load()?.token == "T")
        try store.clear()
        #expect(try store.load() == nil)
    }
}
