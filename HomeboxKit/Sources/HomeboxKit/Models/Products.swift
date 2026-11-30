import Foundation

/// One result of `GET /v1/products/search-from-barcode`.
///
/// The server queries its configured product databases and returns an item
/// draft in `item`, ready to prefill the create-item form.
public struct BarcodeProduct: Codable, Hashable, Sendable {
    public var barcode: String
    public var imageBase64: String?
    public var imageURL: String?
    public var item: EntityCreate
    public var manufacturer: String?
    public var modelNumber: String?
    public var notes: String?
    public var searchEngineName: String?

    private enum CodingKeys: String, CodingKey {
        case barcode, imageBase64, imageURL, item, manufacturer, modelNumber, notes
        case searchEngineName = "search_engine_name"
    }
}
