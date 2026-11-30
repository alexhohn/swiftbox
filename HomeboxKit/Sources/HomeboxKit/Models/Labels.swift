import Foundation

/// `GET /v1/label-templates`: labels the current user owns or that are shared.
public struct LabelTemplateSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var description: String
    /// Dimensions in millimetres.
    public var width: Double
    public var height: Double
    public var preset: String?
    public var isShared: Bool
    public var isOwner: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var sheetLayout: SheetLayout?

    public init(
        id: UUID,
        name: String,
        description: String = "",
        width: Double,
        height: Double,
        preset: String? = nil,
        isShared: Bool = false,
        isOwner: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        sheetLayout: SheetLayout? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.width = width
        self.height = height
        self.preset = preset
        self.isShared = isShared
        self.isOwner = isOwner
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sheetLayout = sheetLayout
    }
}

/// Avery-style sheet geometry, shared by templates and presets.
public struct SheetLayout: Codable, Hashable, Sendable {
    public var pageWidth: Double
    public var pageHeight: Double
    public var columns: Int
    public var rows: Int
    public var marginTop: Double
    public var marginLeft: Double
    public var gutterH: Double
    public var gutterV: Double

    public init(
        pageWidth: Double,
        pageHeight: Double,
        columns: Int,
        rows: Int,
        marginTop: Double,
        marginLeft: Double,
        gutterH: Double,
        gutterV: Double
    ) {
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.columns = columns
        self.rows = rows
        self.marginTop = marginTop
        self.marginLeft = marginLeft
        self.gutterH = gutterH
        self.gutterV = gutterV
    }
}

/// `GET /v1/label-templates/presets`.
public struct LabelPreset: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var brand: String
    public var description: String
    public var width: Double
    public var height: Double
    public var continuous: Bool
    public var twoColor: Bool
    public var sheetLayout: SheetLayout?

    public var id: String { key }
}

/// `GET /v1/label-templates/barcode-formats`.
public struct BarcodeFormatInfo: Codable, Hashable, Sendable, Identifiable {
    public var format: String
    public var name: String
    public var description: String
    public var is2D: Bool
    /// `0` means unlimited.
    public var maxLength: Int
    public var contentType: String

    public var id: String { format }
}

public enum LabelRenderFormat: String, Codable, Sendable {
    case png
    case pdf
}

/// `POST /v1/label-templates/{id}/render`.
public struct LabelRenderRequest: Codable, Hashable, Sendable {
    public var itemIds: [UUID]
    public var format: LabelRenderFormat
    public var pageSize: String?
    public var showCutGuides: Bool
    public var skipLabels: Int?
    /// Optional JSON string overriding the saved canvas. Left `nil` to use it.
    public var canvasData: String?

    public init(
        itemIds: [UUID],
        format: LabelRenderFormat = .png,
        pageSize: String? = nil,
        showCutGuides: Bool = false,
        skipLabels: Int? = nil,
        canvasData: String? = nil
    ) {
        self.itemIds = itemIds
        self.format = format
        self.pageSize = pageSize
        self.showCutGuides = showCutGuides
        self.skipLabels = skipLabels
        self.canvasData = canvasData
    }
}

/// `POST /v1/label-templates/{id}/print`.
public struct LabelPrintResult: Codable, Hashable, Sendable {
    public var success: Bool
    public var message: String
    public var labelCount: Int
}
