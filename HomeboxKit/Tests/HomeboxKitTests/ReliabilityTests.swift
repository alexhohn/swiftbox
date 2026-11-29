import Foundation
import Testing
@testable import HomeboxKit

/// Counts calls; thread-safe for the URL protocol callbacks.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
    var count: Int { lock.withLock { value } }
}

@Suite("Errors")
struct ErrorKindTests {
    @Test func kinds() {
        #expect(HomeboxError.unauthorized(message: nil).kind == .sessionExpired)
        #expect(HomeboxError.server(status: 403, message: nil).kind == .forbidden)
        #expect(HomeboxError.server(status: 404, message: nil).kind == .notFound)
        #expect(HomeboxError.server(status: 503, message: nil).kind == .serverError)
        #expect(HomeboxError.server(status: 422, message: nil).kind == .other)
        #expect(HomeboxError.decoding("x").kind == .decoding)
        #expect(HomeboxError.from(URLError(.notConnectedToInternet)).isOffline)
        #expect(HomeboxError.from(URLError(.timedOut)).kind == .network)
        #expect(HomeboxError.from(URLError(.badURL)).kind == .other)
    }

    @Test func backoffDoubles() {
        let policy = RetryPolicy(maxRetries: 3, baseDelay: .milliseconds(100))
        #expect(policy.delay(forAttempt: 0) == .milliseconds(100))
        #expect(policy.delay(forAttempt: 2) == .milliseconds(400))
    }
}

extension APIClientTests {
    @Test func getIsRetriedOn503ThenSucceeds() async throws {
        let calls = Counter()
        let session = MockURLProtocol.session { _ in
            calls.next() < 3
                ? .init(status: 503, body: Data(#"{"error":"busy"}"#.utf8))
                : .init(status: 200, body: try! fixture("tags"))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: RetryPolicy(maxRetries: 2, baseDelay: .zero))
        let tags = try await client.tags()
        #expect(!tags.isEmpty)
        #expect(calls.count == 3)
    }

    @Test func retriesStopAfterTheLimit() async throws {
        let calls = Counter()
        let session = MockURLProtocol.session { _ in
            _ = calls.next()
            return .init(status: 503, body: Data(#"{"error":"busy"}"#.utf8))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: RetryPolicy(maxRetries: 2, baseDelay: .zero))
        await #expect(throws: HomeboxError.server(status: 503, message: "busy")) { _ = try await client.tags() }
        #expect(calls.count == 3)
    }

    @Test func writesAreNeverRetried() async throws {
        let calls = Counter()
        let session = MockURLProtocol.session { _ in
            _ = calls.next()
            return .init(status: 503, body: Data(#"{"error":"busy"}"#.utf8))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: RetryPolicy(maxRetries: 2, baseDelay: .zero))
        await #expect(throws: HomeboxError.self) { _ = try await client.createEntity(EntityCreate(name: "x")) }
        #expect(calls.count == 1)
    }

    @Test func unreachableServerIsANetworkError() async throws {
        // Nothing listens on port 1 of the loopback interface.
        let client = APIClient(serverURL: URL(string: "http://127.0.0.1:1")!, retryPolicy: .none)
        do {
            _ = try await client.status()
            Issue.record("expected an error")
        } catch let error as HomeboxError {
            #expect(error.isOffline)
        }
    }

    @Test func forbiddenAndNotFound() async throws {
        let session = MockURLProtocol.session { request in
            request.url!.path().hasSuffix("tags")
                ? .init(status: 403, body: Data(#"{"error":"forbidden"}"#.utf8))
                : .init(status: 404, body: Data(#"{"error":"not found"}"#.utf8))
        }
        let client = APIClient(serverURL: server, session: session, retryPolicy: .none)
        await #expect(throws: HomeboxError.server(status: 403, message: "forbidden")) { _ = try await client.tags() }
        do {
            _ = try await client.entity(id: UUID())
        } catch let error as HomeboxError {
            #expect(error.kind == .notFound)
        }
    }

    @Test func refreshAfter401RenewsTheToken() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 200, body: try! fixture("refresh")) }
        let store = InMemoryTokenStore(StoredSession(
            serverURL: server, token: "OLD", attachmentToken: "A", expiresAt: Date().addingTimeInterval(30 * 24 * 3600)
        ))
        let auth = AuthService(store: store, urlSession: session)
        let renewed = try await auth.refresh() // even though far from expiry
        #expect(renewed.token == "REDACTEDSESSIONTOKEN")
    }

    @Test func refreshRefusedEndsTheSession() async throws {
        let session = MockURLProtocol.session { _ in .init(status: 401, body: try! fixture("error-unauthorized")) }
        let auth = AuthService(
            store: InMemoryTokenStore(StoredSession(serverURL: server, token: "OLD", attachmentToken: "A", expiresAt: .now)),
            urlSession: session
        )
        await #expect(throws: HomeboxError.self) { try await auth.refresh() }
    }
}
