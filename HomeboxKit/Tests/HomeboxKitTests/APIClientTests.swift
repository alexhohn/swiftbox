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
                  url: URL(string: "http://umbrel.local:2000/app-auth?app=homebox"))
        }
        let client = APIClient(serverURL: URL(string: "http://umbrel.local:7745")!, session: session)
        do {
            _ = try await client.status()
            Issue.record("expected an error")
        } catch let HomeboxError.notHomeboxAPI(_, _, finalURL) {
            #expect(finalURL?.host() == "umbrel.local")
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
