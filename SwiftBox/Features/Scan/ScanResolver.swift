import Foundation
import HomeboxKit

/// What to do with a scanned or typed code.
enum ScanOutcome: Equatable {
    case open(Route)
    case createItem(barcode: String)
    /// Several items contain the barcode: let the user pick from the results.
    case showMatches(barcode: String)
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
            // Homebox has no dedicated barcode field: an EAN can only point to
            // an item if it was entered in a searched field (name, serial,
            // model, notes or a custom field). A failed lookup must never
            // prevent creating a new item.
            if let result = try? await api.entities(EntityQuery(search: barcode)) {
                let matches = result.items.filter { !$0.isLocation }
                if matches.count == 1 { return .open(.item(matches[0].id)) }
                if matches.count > 1 { return .showMatches(barcode: barcode) }
            }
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
