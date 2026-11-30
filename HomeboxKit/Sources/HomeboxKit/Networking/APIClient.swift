import Foundation

public enum HomeboxError: Error, Sendable, Equatable, LocalizedError {
    case invalidServerURL(String)
    case unauthorized(message: String?)
    /// Any other HTTP error status (403, 404, 5xx…).
    case server(status: Int, message: String?)
    /// The server answered with something that is not the Homebox API,
    /// typically an HTML login page from a reverse proxy (Umbrel, Authelia…).
    case notHomeboxAPI(status: Int, contentType: String?, finalURL: URL?)
    case decoding(String)
    /// The request did not reach the server (no network, timeout, DNS…).
    case network(code: Int, details: String)
    case transport(String)

    /// Coarse category, for user-facing messages and retry decisions.
    public enum Kind: Sendable, Equatable {
        case network, sessionExpired, forbidden, notFound, serverError, decoding
        case notHomebox, invalidURL, other
    }

    public var kind: Kind {
        switch self {
        case .invalidServerURL: .invalidURL
        case .unauthorized: .sessionExpired
        case .server(let status, _):
            switch status {
            case 403: .forbidden
            case 404: .notFound
            case 500...599: .serverError
            default: .other
            }
        case .notHomeboxAPI: .notHomebox
        case .decoding: .decoding
        case .network: .network
        case .transport: .other
        }
    }

    /// The server could not be reached: show cached data.
    public var isOffline: Bool { kind == .network }

    /// URL errors that mean "no connection to the server".
    static let networkCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
        .timedOut, .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .secureConnectionFailed,
    ]

    static func from(_ error: URLError) -> HomeboxError {
        networkCodes.contains(error.code)
            ? .network(code: error.code.rawValue, details: error.localizedDescription)
            : .transport(error.localizedDescription)
    }

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL(let s):
            return "Invalid server URL: \(s)"
        case .unauthorized(let message):
            return message ?? "Unauthorized"
        case .server(let status, let message):
            return "Server error \(status)" + (message.map { ": \($0)" } ?? "")
        case .notHomeboxAPI(_, _, let url):
            return "The server did not answer like the Homebox API"
                + (url.map { " (redirected to \($0.host() ?? $0.absoluteString))" } ?? "")
                + ". A reverse proxy or an authentication page may be in front of it."
        case .decoding(let details):
            return "Unexpected response format: \(details)"
        case .network(_, let details), .transport(let details):
            return details
        }
    }
}

/// Retries of idempotent GET requests on network errors and 502/503/504,
/// with exponential backoff.
public struct RetryPolicy: Sendable {
    public var maxRetries: Int
    public var baseDelay: Duration

    public init(maxRetries: Int = 2, baseDelay: Duration = .milliseconds(400)) {
        self.maxRetries = maxRetries
        self.baseDelay = baseDelay
    }

    public static let none = RetryPolicy(maxRetries: 0)

    func delay(forAttempt attempt: Int) -> Duration {
        baseDelay * (1 << attempt)
    }

    static func isRetryable(status: Int) -> Bool { [502, 503, 504].contains(status) }
}

/// Supplies the raw session token (without `Bearer `) for each request.
public typealias TokenProvider = @Sendable () async -> String?

/// Thin async/await client for the Homebox REST API (`/api/v1`).
public final class APIClient: Sendable {
    public let baseURL: URL
    /// Collection (Homebox group) sent as `X-Tenant` with every request.
    /// `nil` uses the account's default collection.
    public let tenantID: UUID?
    private let session: URLSession
    private let tokenProvider: TokenProvider
    private let decoder = HomeboxCoding.makeDecoder()
    public let retryPolicy: RetryPolicy

    /// - Parameter serverURL: the Homebox root (e.g. `https://homebox.example.com`),
    ///   with or without a trailing `/api`.
    public init(
        serverURL: URL,
        session: URLSession = .shared,
        retryPolicy: RetryPolicy = RetryPolicy(),
        tenantID: UUID? = nil,
        tokenProvider: @escaping TokenProvider = { nil }
    ) {
        self.baseURL = APIClient.apiBase(for: serverURL)
        self.tenantID = tenantID
        self.session = session
        self.retryPolicy = retryPolicy
        self.tokenProvider = tokenProvider
    }

    /// Normalizes user input like `homebox.local:7745` into `http://homebox.local:7745`.
    public static func normalizeServerURL(_ input: String) throws -> URL {
        var string = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !string.isEmpty else { throw HomeboxError.invalidServerURL(input) }
        if !string.contains("://") { string = "http://" + string }
        while string.hasSuffix("/") { string.removeLast() }
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host() != nil
        else { throw HomeboxError.invalidServerURL(input) }
        return url
    }

    static func apiBase(for serverURL: URL) -> URL {
        guard var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else {
            return serverURL.appending(path: "api")
        }
        var segments = components.path.split(separator: "/").map(String.init)
        if segments.last == "v1", segments.dropLast().last == "api" { segments.removeLast() }
        if segments.last != "api" { segments.append("api") }
        components.path = "/" + segments.joined(separator: "/")
        components.query = nil
        return components.url ?? serverURL.appending(path: "api")
    }

    // MARK: Endpoints

    public func status() async throws -> APISummary {
        try await send(.get("/v1/status"), authenticated: false)
    }

    public func login(_ form: LoginForm) async throws -> TokenResponse {
        try await send(.post("/v1/users/login", body: form), authenticated: false)
    }

    public func refresh() async throws -> RefreshResponse {
        try await send(.get("/v1/users/refresh"))
    }

    public func logout() async throws {
        let _: Empty = try await send(.post("/v1/users/logout", body: Optional<Empty>.none))
    }

    /// `POST /v1/users/logout/all`: signs the account out everywhere else too.
    public func logoutAllSessions() async throws {
        let _: Empty = try await send(.post("/v1/users/logout/all", body: Optional<Empty>.none))
    }

    public func currentUser() async throws -> User {
        let wrapped: Wrapped<User> = try await send(.get("/v1/users/self"))
        return wrapped.item
    }

    /// `PUT /v1/users/self`. Only name and email can be changed there.
    @discardableResult
    public func updateProfile(_ body: UserProfileUpdate) async throws -> User {
        let wrapped: Wrapped<User> = try await send(.json("PUT", "/v1/users/self", body: body))
        return wrapped.item
    }

    /// `PUT /v1/users/self/change-password`. The handler's Swagger comment says
    /// `/v1/users/change-password`, but the registered route is authoritative.
    public func changePassword(_ body: PasswordChange) async throws {
        let _: Empty = try await send(.json("PUT", "/v1/users/self/change-password", body: body))
    }

    public func apiKeys() async throws -> [APIKey] {
        try await send(.get("/v1/users/self/api-keys"))
    }

    /// The token is returned exactly once; it is never stored by SwiftBox.
    public func createAPIKey(_ body: APIKeyCreation) async throws -> CreatedAPIKey {
        try await send(.json("POST", "/v1/users/self/api-keys", body: body))
    }

    public func deleteAPIKey(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/users/self/api-keys/\(id.uuidString.lowercased())"))
    }

    public func entityTypes() async throws -> [EntityType] {
        try await send(.get("/v1/entity-types"))
    }

    public func tags() async throws -> [Tag] {
        try await send(.get("/v1/tags"))
    }

    public func entities(_ query: EntityQuery = EntityQuery()) async throws -> EntityListResult {
        try await send(.get("/v1/entities", query: query.queryItems))
    }

    public func entity(id: UUID) async throws -> Entity {
        try await send(.get("/v1/entities/\(id.uuidString.lowercased())"))
    }

    public func tree(withItems: Bool = false) async throws -> [TreeItem] {
        try await send(.get("/v1/entities/tree", query: withItems ? [URLQueryItem(name: "withItems", value: "true")] : []))
    }

    /// `GET /v1/groups/all`: every collection the user belongs to.
    public func groups() async throws -> [HomeboxGroup] {
        let groups: [HomeboxGroup]? = try await send(.get("/v1/groups/all"))
        return groups ?? []
    }

    /// `GET /v1/groups`: the current collection (name, currency).
    public func group() async throws -> HomeboxGroup {
        try await send(.get("/v1/groups"))
    }

    /// `GET /v1/currencies`: codes accepted by `PUT /v1/groups`.
    public func currencies() async throws -> [Currency] {
        try await send(.get("/v1/currencies"))
    }

    /// `PUT /v1/groups`: renames the collection selected by `X-Tenant`.
    @discardableResult
    public func updateGroup(_ body: GroupUpdate) async throws -> HomeboxGroup {
        try await send(.json("PUT", "/v1/groups", body: body))
    }

    /// `POST /v1/groups`: creates a collection owned by the current user.
    @discardableResult
    public func createGroup(_ body: GroupCreation) async throws -> HomeboxGroup {
        try await send(.json("POST", "/v1/groups", body: body))
    }

    /// `DELETE /v1/groups`: deletes the collection selected by `X-Tenant`.
    /// The server refuses to delete the user's last collection.
    public func deleteGroup() async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/groups"))
    }

    // MARK: Groups and members

    /// `GET /v1/groups/members`.
    public func groupMembers() async throws -> [GroupMember] {
        try await send(.get("/v1/groups/members"))
    }

    /// `POST /v1/groups/invitations`. The token is only returned once.
    public func createGroupInvitation(_ body: GroupInvitationCreation) async throws -> GroupInvitation {
        try await send(.post("/v1/groups/invitations", body: body))
    }

    /// `GET /v1/groups/invitations`.
    public func groupInvitations() async throws -> [GroupInvitation] {
        try await send(.get("/v1/groups/invitations"))
    }

    /// `POST /v1/groups/invitations/{id}` accepts an invitation by token.
    public func acceptGroupInvitation(token: String) async throws -> GroupInvitationAcceptance {
        try await send(.post("/v1/groups/invitations/\(token)", body: Optional<Empty>.none))
    }

    /// `DELETE /v1/groups/invitations/{id}` revokes an invitation.
    public func deleteGroupInvitation(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/groups/invitations/\(id.uuidString.lowercased())"))
    }

    /// `DELETE /v1/groups/members/{userID}` removes a member from the current collection.
    public func removeGroupMember(id userID: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/groups/members/\(userID.uuidString.lowercased())"))
    }

    // MARK: Item templates

    /// `GET /v1/templates`.
    public func itemTemplates() async throws -> [EntityTemplateSummary] {
        try await send(.get("/v1/templates"))
    }

    /// `GET /v1/templates/{id}`.
    public func itemTemplate(id: UUID) async throws -> EntityTemplate {
        try await send(.get("/v1/templates/\(id.uuidString.lowercased())"))
    }

    /// `POST /v1/templates/{id}/create-item`.
    public func createItem(from templateID: UUID, creation: TemplateItemCreation) async throws -> Entity {
        try await send(.post("/v1/templates/\(templateID.uuidString.lowercased())/create-item", body: creation))
    }

    // MARK: Products, QR codes and entity types

    /// `GET /v1/products/search-from-barcode`: product drafts from the server's
    /// configured databases. An empty result means the lookup found nothing.
    /// The handler reads `productEAN` (its Swagger comment says `data`, but the
    /// `schema:` tag is authoritative). Homebox answers 204 when no provider
    /// knows the barcode.
    public func productSearch(barcode: String) async throws -> [BarcodeProduct] {
        try await send(.get("/v1/products/search-from-barcode", query: [URLQueryItem(name: "productEAN", value: barcode)]))
    }

    /// `GET /v1/qrcode?data=…`: a JPEG encoding of any text (a Homebox item URL
    /// makes the code scannable by the app).
    public func qrcode(data: String) async throws -> Data {
        try await sendData(.get("/v1/qrcode", query: [URLQueryItem(name: "data", value: data)]), accept: "image/jpeg")
    }

    /// `POST /v1/entity-types`.
    public func createEntityType(_ body: EntityTypeCreate) async throws -> EntityType {
        try await send(.json("POST", "/v1/entity-types", body: body))
    }

    /// `PUT /v1/entity-types/{id}`.
    public func updateEntityType(_ body: EntityTypeUpdate) async throws -> EntityType {
        try await send(.json("PUT", "/v1/entity-types/\(body.id.uuidString.lowercased())", body: body))
    }

    /// `DELETE /v1/entity-types/{id}` (204). Items keep their type name.
    public func deleteEntityType(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/entity-types/\(id.uuidString.lowercased())"))
    }

    // MARK: Notifiers

    public func notifiers() async throws -> [Notifier] {
        try await send(.get("/v1/notifiers"))
    }

    public func createNotifier(_ body: NotifierCreate) async throws -> Notifier {
        var body = body
        body.url = NotifierURL.normalized(body.url)
        return try await send(.json("POST", "/v1/notifiers", body: body))
    }

    public func updateNotifier(id: UUID, _ body: NotifierUpdate) async throws -> Notifier {
        var body = body
        body.url = NotifierURL.normalized(body.url)
        return try await send(.json("PUT", "/v1/notifiers/\(id.uuidString.lowercased())", body: body))
    }

    public func deleteNotifier(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/notifiers/\(id.uuidString.lowercased())"))
    }

    /// `POST /v1/notifiers/test` with `{"url": "…"}` in the body (200 with no
    /// useful payload). The Swagger comment mentions a query parameter, but
    /// the handler decodes a JSON body through `adapters.Action`.
    public func testNotifier(url: String) async throws {
        struct TestBody: Codable { let url: String }
        let body = TestBody(url: NotifierURL.normalized(url))
        let _: Empty = try await send(.json("POST", "/v1/notifiers/test", body: body))
    }

    // MARK: Collection exports and imports

    /// `GET /v1/group/exports`: tracked jobs, newest first.
    public func collectionExports() async throws -> [CollectionExport] {
        let result: Results<CollectionExport> = try await send(.get("/v1/group/exports"))
        return result.items
    }

    /// `POST /v1/group/exports` (202): enqueues a zip of the collection.
    public func startCollectionExport() async throws -> CollectionExport {
        try await send(.post("/v1/group/exports", body: Optional<Empty>.none))
    }

    public func collectionExport(id: UUID) async throws -> CollectionExport {
        try await send(.get("/v1/group/exports/\(id.uuidString.lowercased())"))
    }

    public func deleteCollectionExport(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/group/exports/\(id.uuidString.lowercased())"))
    }

    /// Downloads the finished zip artifact.
    public func downloadCollectionExport(id: UUID) async throws -> Data {
        try await sendData(.get("/v1/group/exports/\(id.uuidString.lowercased())/download"), accept: "application/zip")
    }

    /// `POST /v1/group/import` (202): uploads a collection zip into an empty
    /// collection, returning a tracked import job. Multipart field `file`.
    public func importCollectionZip(_ data: Data, filename: String = "collection.zip") async throws -> CollectionExport {
        let boundary = "SwiftBox-\(UUID().uuidString)"
        let safeName = filename.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\nContent-Type: application/zip\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = Request(method: "POST", path: "/v1/group/import")
        request.body = body
        request.contentType = "multipart/form-data; boundary=\(boundary)"
        return try await send(request)
    }

    /// `GET /v1/entities/export`: every item as CSV (includes warranty dates,
    /// which the list endpoint does not return).
    public func exportCSV() async throws -> Data {
        let token = await tokenProvider()
        var request = makeURLRequest(.get("/v1/entities/export"), token: token)
        request.setValue("text/csv", forHTTPHeaderField: "Accept")
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else { throw httpError(http, data: data) }
        return data
    }

    /// `POST /v1/entities/import` (204): creates the items of a Homebox CSV,
    /// with their locations and tags, or updates those whose `HB.import_ref`
    /// was imported before. Multipart field `csv`. Check the file with
    /// `CSVImportPreview.read` first: the server reports no counts.
    public func importCSV(_ data: Data, filename: String = "import.csv") async throws {
        let boundary = "SwiftBox-\(UUID().uuidString)"
        let safeName = filename.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"csv\"; filename=\"\(safeName)\"\r\nContent-Type: text/csv\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = Request(method: "POST", path: "/v1/entities/import")
        request.body = body
        request.contentType = "multipart/form-data; boundary=\(boundary)"
        let _: Empty = try await send(request)
    }

    // MARK: Statistics

    /// `GET /v1/groups/statistics`.
    public func statistics() async throws -> GroupStatistics {
        try await send(.get("/v1/groups/statistics"))
    }

    /// `GET /v1/groups/statistics/locations`: value per location. The server
    /// sends `null` instead of `[]` when there is nothing to count.
    public func locationTotals() async throws -> [OrganizerTotal] {
        let totals: [OrganizerTotal]? = try await send(.get("/v1/groups/statistics/locations"))
        return totals ?? []
    }

    /// `GET /v1/groups/statistics/tags`: value per tag (`null` when empty).
    public func tagTotals() async throws -> [OrganizerTotal] {
        let totals: [OrganizerTotal]? = try await send(.get("/v1/groups/statistics/tags"))
        return totals ?? []
    }

    /// `GET /v1/groups/statistics/purchase-price`. Dates are `yyyy-MM-dd`;
    /// the server defaults to the last month when they are omitted.
    public func purchasePriceHistory(from start: Date? = nil, to end: Date? = nil) async throws -> ValueOverTime {
        var query: [URLQueryItem] = []
        if let start { query.append(URLQueryItem(name: "start", value: Self.dayString(start))) }
        if let end { query.append(URLQueryItem(name: "end", value: Self.dayString(end))) }
        return try await send(.get("/v1/groups/statistics/purchase-price", query: query))
    }

    /// `GET /v1/reporting/bill-of-materials`: CSV of every item and its
    /// components, in the current collection.
    public func billOfMaterials() async throws -> Data {
        let token = await tokenProvider()
        var request = makeURLRequest(.get("/v1/reporting/bill-of-materials"), token: token)
        request.setValue("text/csv", forHTTPHeaderField: "Accept")
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else { throw httpError(http, data: data) }
        return data
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    // MARK: Maintenance

    /// `GET /v1/entities/{id}/maintenance?status=…`.
    public func maintenance(entityID: UUID, status: MaintenanceStatus = .both) async throws -> [MaintenanceEntry] {
        try await send(.get("/v1/entities/\(entityID.uuidString.lowercased())/maintenance",
                            query: [URLQueryItem(name: "status", value: status.rawValue)]))
    }

    /// `GET /v1/maintenance?status=…`: every item of the collection.
    public func allMaintenance(status: MaintenanceStatus = .scheduled) async throws -> [MaintenanceEntry] {
        try await send(.get("/v1/maintenance", query: [URLQueryItem(name: "status", value: status.rawValue)]))
    }

    public func createMaintenance(entityID: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry {
        try await send(.json("POST", "/v1/entities/\(entityID.uuidString.lowercased())/maintenance", body: input))
    }

    public func updateMaintenance(id: UUID, _ input: MaintenanceInput) async throws -> MaintenanceEntry {
        try await send(.json("PUT", "/v1/maintenance/\(id.uuidString.lowercased())", body: input))
    }

    public func deleteMaintenance(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/maintenance/\(id.uuidString.lowercased())"))
    }

    /// `POST /v1/tags`.
    public func createTag(_ body: TagCreate) async throws -> Tag {
        try await send(.json("POST", "/v1/tags", body: body))
    }

    /// `PUT /v1/tags/{id}`.
    public func updateTag(_ body: TagUpdate) async throws -> Tag {
        try await send(.json("PUT", "/v1/tags/\(body.id.uuidString.lowercased())", body: body))
    }

    /// `DELETE /v1/tags/{id}` (204). Items keep existing, without this tag.
    public func deleteTag(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/tags/\(id.uuidString.lowercased())"))
    }

    /// Replaces the tags of an entity (`PATCH /v1/entities/{id}` with `tagIds`).
    public func setTags(_ tagIDs: [UUID], on entityID: UUID) async throws -> Entity {
        try await patchEntity(EntityPatch(id: entityID, tagIds: tagIDs))
    }

    /// `GET /v1/assets/{id}`: entities with this asset ID (normally one).
    public func entities(assetID: AssetID) async throws -> EntityListResult {
        try await send(.get("/v1/assets/\(assetID.description)"))
    }

    /// `POST /v1/entities`. Returns the created entity (with its asset ID).
    public func createEntity(_ body: EntityCreate) async throws -> Entity {
        try await send(.json("POST", "/v1/entities", body: body))
    }

    /// `PUT /v1/entities/{id}`: replaces every field of the entity.
    public func updateEntity(_ body: EntityUpdate) async throws -> Entity {
        try await send(.json("PUT", "/v1/entities/\(body.id.uuidString.lowercased())", body: body))
    }

    /// `PATCH /v1/entities/{id}`: changes only the fields set in `body`.
    public func patchEntity(_ body: EntityPatch) async throws -> Entity {
        try await send(.json("PATCH", "/v1/entities/\(body.id.uuidString.lowercased())", body: body))
    }

    /// `DELETE /v1/entities/{id}` (204).
    public func deleteEntity(id: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: "/v1/entities/\(id.uuidString.lowercased())"))
    }

    /// `POST /v1/entities/{id}/duplicate` (201).
    public func duplicateEntity(id: UUID, options: DuplicateOptions = DuplicateOptions()) async throws -> Entity {
        try await send(.json("POST", "/v1/entities/\(id.uuidString.lowercased())/duplicate", body: options))
    }

    /// `GET /v1/entities/{id}/path`: root first, requested entity last.
    public func entityPath(id: UUID) async throws -> [EntityPath] {
        try await send(.get("/v1/entities/\(id.uuidString.lowercased())/path"))
    }

    /// `GET /v1/entities/fields`: names already used by custom fields.
    public func customFieldNames() async throws -> [String] {
        try await send(.get("/v1/entities/fields"))
    }

    /// `GET /v1/entities/fields/values?field=…`: existing values for one name.
    public func customFieldValues(field: String) async throws -> [String] {
        try await send(.get("/v1/entities/fields/values", query: [URLQueryItem(name: "field", value: field)]))
    }

    /// `POST /v1/entities/{id}/attachments` (multipart). Returns the updated entity.
    public func uploadAttachment(entityID: UUID, _ upload: AttachmentUpload) async throws -> Entity {
        let boundary = "SwiftBox-\(UUID().uuidString)"
        var request = Request(method: "POST", path: "/v1/entities/\(entityID.uuidString.lowercased())/attachments")
        request.body = upload.multipartBody(boundary: boundary)
        request.contentType = "multipart/form-data; boundary=\(boundary)"
        return try await send(request)
    }

    private func attachmentPath(_ entityID: UUID, _ attachmentID: UUID) -> String {
        "/v1/entities/\(entityID.uuidString.lowercased())/attachments/\(attachmentID.uuidString.lowercased())"
    }

    /// `PUT …/attachments/{id}`: change the type or make a photo primary.
    public func updateAttachment(entityID: UUID, attachmentID: UUID, _ body: AttachmentUpdate) async throws -> Entity {
        try await send(.json("PUT", attachmentPath(entityID, attachmentID), body: body))
    }

    /// `DELETE …/attachments/{id}` (204).
    public func deleteAttachment(entityID: UUID, attachmentID: UUID) async throws {
        let _: Empty = try await send(Request(method: "DELETE", path: attachmentPath(entityID, attachmentID)))
    }

    /// Downloads an attachment's file. Returns its bytes and the server's MIME type.
    public func downloadAttachment(entityID: UUID, attachmentID: UUID) async throws -> (data: Data, mimeType: String?) {
        let token = await tokenProvider()
        var request = makeURLRequest(.get(attachmentPath(entityID, attachmentID)), token: token)
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else { throw httpError(http, data: data) }
        return (data, http.value(forHTTPHeaderField: "Content-Type"))
    }

    /// URL of an attachment file, authenticated with the attachment token
    /// (usable directly by `AsyncImage`, which cannot set headers).
    public func attachmentURL(entityID: UUID, attachmentID: UUID, attachmentToken: String) -> URL {
        url(for: "/v1/entities/\(entityID.uuidString.lowercased())/attachments/\(attachmentID.uuidString.lowercased())")
            .appending(queryItems: [URLQueryItem(name: "access_token", value: attachmentToken)]
                + (tenantID.map { [URLQueryItem(name: "tenant", value: $0.uuidString.lowercased())] } ?? []))
    }

    // MARK: Labels

    public func labelTemplates() async throws -> [LabelTemplateSummary] {
        try await send(.get("/v1/label-templates"))
    }

    public func labelPresets() async throws -> [LabelPreset] {
        try await send(.get("/v1/label-templates/presets"))
    }

    public func barcodeFormats() async throws -> [BarcodeFormatInfo] {
        try await send(.get("/v1/label-templates/barcode-formats"))
    }

    /// Preview of a saved template, as PNG bytes.
    public func previewLabelTemplate(id: UUID) async throws -> Data {
        try await sendData(.get("/v1/label-templates/\(id.uuidString.lowercased())/preview"), accept: "image/png")
    }

    /// Renders one or more items with a saved template. PNG or PDF bytes.
    public func renderLabelTemplate(id: UUID, _ body: LabelRenderRequest) async throws -> Data {
        try await sendData(
            .json("POST", "/v1/label-templates/\(id.uuidString.lowercased())/render", body: body),
            accept: body.format == .pdf ? "application/pdf" : "image/png"
        )
    }

    /// Legacy server-side label generator for one item (no `print` parameter:
    /// the server returns PNG data rather than sending it to a printer).
    public func labelImage(entityID: UUID) async throws -> Data {
        try await sendData(.get("/v1/labelmaker/item/\(entityID.uuidString.lowercased())"), accept: "image/png")
    }

    /// Legacy server-side label generator for an asset ID.
    public func labelImage(assetID: AssetID) async throws -> Data {
        try await sendData(.get("/v1/labelmaker/asset/\(assetID.description)"), accept: "image/png")
    }

    // MARK: Transport

    struct Request {
        var method: String
        var path: String
        var query: [URLQueryItem] = []
        var body: Data?
        var contentType = "application/json"

        static func get(_ path: String, query: [URLQueryItem] = []) -> Request {
            Request(method: "GET", path: path, query: query)
        }

        static func post<B: Encodable>(_ path: String, body: B?) -> Request {
            Request(method: "POST", path: path, body: body.flatMap { try? HomeboxCoding.makeEncoder().encode($0) })
        }

        static func json<B: Encodable>(_ method: String, _ path: String, body: B) -> Request {
            Request(method: method, path: path, body: try? HomeboxCoding.makeEncoder().encode(body))
        }
    }

    struct Empty: Codable {}

    func url(for path: String) -> URL {
        baseURL.appending(path: path)
    }

    func makeURLRequest(_ request: Request, token: String?) -> URLRequest {
        var url = url(for: request.path)
        if !request.query.isEmpty { url.append(queryItems: request.query) }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue(request.contentType, forHTTPHeaderField: "Content-Type")
        }
        if let token, !token.isEmpty {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let tenantID {
            urlRequest.setValue(tenantID.uuidString.lowercased(), forHTTPHeaderField: "X-Tenant")
        }
        return urlRequest
    }

    /// Sends a request; GET requests are retried per `retryPolicy`.
    func perform(_ urlRequest: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let retries = urlRequest.httpMethod == "GET" ? retryPolicy.maxRetries : 0
        var attempt = 0
        while true {
            do {
                let (data, response) = try await session.data(for: urlRequest)
                guard let http = response as? HTTPURLResponse else {
                    throw HomeboxError.transport("Not an HTTP response")
                }
                if attempt < retries, RetryPolicy.isRetryable(status: http.statusCode) {
                    try await Task.sleep(for: retryPolicy.delay(forAttempt: attempt))
                    attempt += 1
                    continue
                }
                return (data, http)
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                let mapped = HomeboxError.from(error)
                guard attempt < retries, mapped.isOffline else { throw mapped }
                try await Task.sleep(for: retryPolicy.delay(forAttempt: attempt))
                attempt += 1
            }
        }
    }

    /// Error for a non-2xx response.
    func httpError(_ http: HTTPURLResponse, data: Data) -> HomeboxError {
        let body = try? decoder.decode(APIErrorBody.self, from: data)
        return http.statusCode == 401
            ? .unauthorized(message: body?.error)
            : .server(status: http.statusCode, message: body?.error)
    }

    func send<T: Decodable>(_ request: Request, authenticated: Bool = true) async throws -> T {
        let token = authenticated ? await tokenProvider() : nil
        let urlRequest = makeURLRequest(request, token: token)
        let (data, http) = try await perform(urlRequest)

        let contentType = http.value(forHTTPHeaderField: "Content-Type")
        let isJSON = contentType?.lowercased().contains("json") ?? false
        let errorBody = isJSON ? try? decoder.decode(APIErrorBody.self, from: data) : nil

        switch http.statusCode {
        case 200..<300:
            if T.self == Empty.self { return Empty() as! T }
            // Homebox answers 204 with no body when a list is empty (e.g. a
            // barcode no provider knows). Decoding `[]` succeeds only for
            // array responses, so this stays generic.
            if data.isEmpty, let empty = try? decoder.decode(T.self, from: Data("[]".utf8)) {
                return empty
            }
            guard isJSON else {
                throw HomeboxError.notHomeboxAPI(status: http.statusCode, contentType: contentType, finalURL: http.url)
            }
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                throw HomeboxError.decoding(String(describing: error))
            }
        case 401:
            throw HomeboxError.unauthorized(message: errorBody?.error)
        default:
            if !isJSON, http.url?.host() != urlRequest.url?.host() {
                throw HomeboxError.notHomeboxAPI(status: http.statusCode, contentType: contentType, finalURL: http.url)
            }
            throw HomeboxError.server(status: http.statusCode, message: errorBody?.error)
        }
    }

    /// Sends a request whose response is an image or a PDF, not JSON.
    func sendData(_ request: Request, accept: String, authenticated: Bool = true) async throws -> Data {
        let token = authenticated ? await tokenProvider() : nil
        var urlRequest = makeURLRequest(request, token: token)
        urlRequest.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, http) = try await perform(urlRequest)

        guard (200..<300).contains(http.statusCode) else {
            let contentType = http.value(forHTTPHeaderField: "Content-Type")
            let isJSON = contentType?.lowercased().contains("json") ?? false
            if !isJSON, http.url?.host() != urlRequest.url?.host() {
                // A reverse proxy redirected us to an HTML login page.
                throw HomeboxError.notHomeboxAPI(status: http.statusCode, contentType: contentType, finalURL: http.url)
            }
            throw httpError(http, data: data)
        }
        return data
    }
}

/// Query for `GET /v1/entities`.
public struct EntityQuery: Hashable, Sendable {
    public var search: String?
    public var page: Int?
    public var pageSize: Int?
    public var tagIDs: [UUID] = []
    public var matchAllTags: Bool = false
    public var parentIDs: [UUID] = []
    public var entityTypeIDs: [UUID] = []
    public var includeArchived: Bool = false
    public var orderBy: String?
    public var orderDirection: String?

    public init(search: String? = nil, page: Int? = nil, pageSize: Int? = nil) {
        self.search = search
        self.page = page
        self.pageSize = pageSize
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let search, !search.isEmpty { items.append(.init(name: "q", value: search)) }
        if let page { items.append(.init(name: "page", value: String(page))) }
        if let pageSize { items.append(.init(name: "pageSize", value: String(pageSize))) }
        // Arrays are sent as repeated keys: tags=a&tags=b
        items += tagIDs.map { .init(name: "tags", value: $0.uuidString.lowercased()) }
        if matchAllTags { items.append(.init(name: "matchAllTags", value: "true")) }
        items += parentIDs.map { .init(name: "parentIds", value: $0.uuidString.lowercased()) }
        items += entityTypeIDs.map { .init(name: "entityTypeIds", value: $0.uuidString.lowercased()) }
        if includeArchived { items.append(.init(name: "includeArchived", value: "true")) }
        if let orderBy { items.append(.init(name: "orderBy", value: orderBy)) }
        if let orderDirection { items.append(.init(name: "orderDirection", value: orderDirection)) }
        return items
    }
}
