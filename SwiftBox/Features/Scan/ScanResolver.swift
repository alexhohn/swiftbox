import Foundation
import HomeboxKit

/// What to do with a scanned or typed code.
enum ScanOutcome: Equatable {
    case open(Route)
    case createItem(barcode: String)
    case message(String)
}

/// Turns a `ScannedCode` into a screen to open, using the server.
@MainActor
enum ScanResolver {
    static func resolve(_ code: ScannedCode, api: any InventoryAPI) async throws -> ScanOutcome {
        switch code.kind {
        case .asset(let assetID):
            let result = try await api.entities(assetID: assetID)
            guard let entity = result.items.first else {
                return .message(notFound(String(localized: "No item has the asset ID \(assetID.description)."), code))
            }
            return .open(entity.isLocation ? .location(entity.id) : .item(entity.id))

        case .item(let id), .location(let id), .entity(let id):
            do {
                let entity = try await api.entity(id: id)
                return .open(entity.isLocation ? .location(entity.id) : .item(entity.id))
            } catch HomeboxError.server(let status, _) where status == 404 || status == 400 {
                return .message(notFound(String(localized: "This label points to an item that does not exist on this server."), code))
            }

        case .product(let barcode):
            return .createItem(barcode: barcode)

        case .unsupportedURL:
            return .message(String(localized: "This QR code is not a Homebox label."))

        case .unknown:
            return .message(String(localized: "Code not recognized. Scan a Homebox label or type an asset ID such as 000-123."))
        }
    }

    private static func notFound(_ message: String, _ code: ScannedCode) -> String {
        guard let host = code.foreignHost else { return message }
        return message + " " + String(localized: "The label was printed by another server (\(host)).")
    }
}
