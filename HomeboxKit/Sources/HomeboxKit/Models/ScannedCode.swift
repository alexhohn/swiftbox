import Foundation

/// What a scanned label, barcode or typed text refers to.
///
/// Homebox labels encode URLs built by the server from its configured base
/// URL (see `v1_ctrl_labelmaker.go` / `v1_ctrl_label_templates.go`):
/// - `<base>/a/000-123` for an asset ID (the web app also serves `/assets/…`),
/// - `<base>/item/<uuid>` and `<base>/location/<uuid>`.
public struct ScannedCode: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case asset(AssetID)
        case item(UUID)
        case location(UUID)
        /// A bare entity UUID: item or location, to be resolved.
        case entity(UUID)
        /// A retail barcode (EAN-8, UPC-A, EAN-13, GTIN-14).
        case product(String)
        /// A URL that is not a Homebox label.
        case unsupportedURL(URL)
        /// Anything else.
        case unknown(String)
    }

    public var kind: Kind
    /// Set when a label URL points to a host other than the connected server.
    /// The code may still resolve (same server under another name).
    public var foreignHost: String?

    public init(kind: Kind, foreignHost: String? = nil) {
        self.kind = kind
        self.foreignHost = foreignHost
    }

    /// Symbologies of retail barcodes, as reported by a scanner.
    public enum Symbology: Sendable {
        case qr, retail, other
    }

    /// Parses a scanned payload or text typed by the user.
    /// - Parameters:
    ///   - server: the connected server, to flag labels from another host.
    ///   - symbology: `.retail` when the scanner read an EAN/UPC barcode.
    public static func parse(_ raw: String, server: URL? = nil, symbology: Symbology = .other) -> ScannedCode {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), let host = url.host() {
            let foreign = isSameServer(url, server) ? nil : host
            guard let kind = labelKind(path: url.path()) else {
                return ScannedCode(kind: .unsupportedURL(url), foreignHost: foreign)
            }
            return ScannedCode(kind: kind, foreignHost: foreign)
        }

        let digits = text.filter(\.isNumber)
        let onlyDigits = !text.isEmpty && digits.count == text.count
        if onlyDigits, symbology == .retail || isRetailBarcode(digits) {
            return ScannedCode(kind: .product(digits))
        }
        if let asset = parseAssetID(text) {
            return ScannedCode(kind: .asset(asset))
        }
        if let uuid = UUID(uuidString: text) {
            return ScannedCode(kind: .entity(uuid))
        }
        return ScannedCode(kind: .unknown(text))
    }

    /// `000-123`, `123`, `000123`, `#000-123`, `A-000-123`… (at most 7 digits
    /// before the dash split, like the server).
    public static func parseAssetID(_ text: String) -> AssetID? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.lowercased().hasPrefix("a-") { value.removeFirst(2) }
        guard !value.isEmpty, value.allSatisfy({ $0.isNumber || $0 == "-" }) else { return nil }
        let digits = value.filter(\.isNumber)
        guard (1...10).contains(digits.count) else { return nil }
        return AssetID(string: digits)
    }

    /// Valid GS1 check digit on 8, 12, 13 or 14 digits.
    public static func isRetailBarcode(_ digits: String) -> Bool {
        guard [8, 12, 13, 14].contains(digits.count), digits.allSatisfy(\.isNumber) else { return false }
        let values = digits.compactMap { $0.wholeNumberValue }
        let body = values.dropLast()
        var sum = 0
        for (offset, value) in body.reversed().enumerated() {
            sum += value * (offset % 2 == 0 ? 3 : 1)
        }
        return (10 - sum % 10) % 10 == values.last
    }

    static func labelKind(path: String) -> Kind? {
        let parts = path.split(separator: "/").map(String.init)
        // Search from the end: the server base URL may have its own path.
        for index in stride(from: parts.count - 2, through: 0, by: -1) {
            let value = parts[index + 1].removingPercentEncoding ?? parts[index + 1]
            switch parts[index].lowercased() {
            case "a", "assets":
                if let asset = parseAssetID(value) { return .asset(asset) }
            case "item":
                if let uuid = UUID(uuidString: value) { return .item(uuid) }
            case "location":
                if let uuid = UUID(uuidString: value) { return .location(uuid) }
            default:
                continue
            }
        }
        return nil
    }

    static func isSameServer(_ url: URL, _ server: URL?) -> Bool {
        guard let server, let serverHost = server.host() else { return true }
        guard url.host()?.lowercased() == serverHost.lowercased() else { return false }
        func port(_ u: URL) -> Int? { u.port ?? (u.scheme?.lowercased() == "https" ? 443 : 80) }
        return port(url) == port(server)
    }
}
