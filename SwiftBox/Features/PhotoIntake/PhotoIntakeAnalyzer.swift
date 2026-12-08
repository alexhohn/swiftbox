import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// An object the analyzer saw in the photos, before the user reviews it.
struct SuggestedItem: Hashable, Sendable {
    var name: String
    var quantity: Int
    var description: String
    /// A general category ("Tools", "Kitchen"…), matched to an item type later.
    var category: String
    /// 0-based index of the photo that shows the object best.
    var photoIndex: Int
}

/// Turns photos into suggested items.
protocol PhotoIntakeAnalyzer: Sendable {
    func suggestItems(in photos: [CGImage], outputLanguage: String) async throws -> [SuggestedItem]
}

/// Whether "Add from Photos" can run on this iPhone, and why not.
enum PhotoIntakeAvailability: Equatable {
    case available
    /// The on-device model reads photos from iOS 27.
    case needsNewerSystem
    case deviceNotEligible
    case appleIntelligenceOff
    /// Apple Intelligence is still downloading its model.
    case modelNotReady
    /// The on-device model of this system cannot read images.
    case noImageSupport

    var explanation: LocalizedStringResource {
        switch self {
        case .available: "Photos are analyzed on this iPhone by Apple Intelligence. Nothing is sent to a server until you add the items."
        case .needsNewerSystem: "Requires iOS 27 or later."
        case .deviceNotEligible: "This iPhone does not support Apple Intelligence."
        case .appleIntelligenceOff: "Turn on Apple Intelligence in the iPhone's Settings to use this feature."
        case .modelNotReady: "Apple Intelligence is still getting ready. Try again later."
        case .noImageSupport: "Apple Intelligence on this iPhone cannot read photos yet."
        }
    }
}

enum PhotoIntake {
    /// `UserDefaults` key of the Settings › Experimental switch.
    static let enabledKey = "experimental.photoIntake"
    /// Photos sent in one analysis: each one takes room in the model's context.
    static let maxPhotos = 3
    /// Longest side of a photo given to the model.
    static let analysisDimension: CGFloat = 1024

    static var availability: PhotoIntakeAvailability {
        #if canImport(FoundationModels) && compiler(>=6.4)
        guard #available(iOS 27.0, *) else { return .needsNewerSystem }
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.capabilities.contains(.vision) ? .available : .noImageSupport
        case .unavailable(.deviceNotEligible): return .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled): return .appleIntelligenceOff
        case .unavailable(.modelNotReady): return .modelNotReady
        case .unavailable: return .deviceNotEligible
        }
        #else
        return .needsNewerSystem
        #endif
    }

    /// The on-device analyzer when it can run, else the canned one in demo
    /// mode (so the flow can be tried on any iPhone), else `nil`.
    static func analyzer(isDemo: Bool) -> (any PhotoIntakeAnalyzer)? {
        #if canImport(FoundationModels) && compiler(>=6.4)
        if #available(iOS 27.0, *), availability == .available {
            return OnDevicePhotoIntakeAnalyzer()
        }
        #endif
        return isDemo ? DemoPhotoIntakeAnalyzer() : nil
    }

    /// The language the app runs in, named for the model's instructions.
    static var outputLanguage: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
    }

    /// Drops empty names and repeated entries (small models sometimes loop),
    /// and keeps quantities and photo indices in range.
    static func cleaned(_ items: [SuggestedItem], photoCount: Int) -> [SuggestedItem] {
        var seen = Set<String>()
        var result: [SuggestedItem] = []
        for var item in items {
            item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            item.description = item.description.trimmingCharacters(in: .whitespacesAndNewlines)
            item.category = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !item.name.isEmpty else { continue }
            let key = item.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            guard seen.insert(key).inserted else { continue }
            item.quantity = min(max(item.quantity, 1), 999)
            item.photoIndex = min(max(item.photoIndex, 0), max(photoCount - 1, 0))
            result.append(item)
        }
        return result
    }
}

enum PhotoIntakeError: LocalizedError {
    case unavailable
    case refused
    case tooMuchContent
    case unsupportedLanguage
    case failed

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "Apple Intelligence is not available on this iPhone right now.")
        case .refused: String(localized: "Apple Intelligence declined to describe these photos.")
        case .tooMuchContent: String(localized: "Too much to analyze at once. Try with fewer photos.")
        case .unsupportedLanguage: String(localized: "Apple Intelligence does not support the app's language.")
        case .failed: String(localized: "The photos could not be analyzed. Try again.")
        }
    }
}

/// Canned answer for demo mode: shows the flow without Apple Intelligence.
struct DemoPhotoIntakeAnalyzer: PhotoIntakeAnalyzer {
    func suggestItems(in photos: [CGImage], outputLanguage: String) async throws -> [SuggestedItem] {
        try await Task.sleep(for: .milliseconds(600))
        return [
            SuggestedItem(
                name: String(localized: "Claw hammer", comment: "Demo photo analysis result"),
                quantity: 1,
                description: String(localized: "Steel head, wooden handle", comment: "Demo photo analysis result"),
                category: "Tools",
                photoIndex: 0
            ),
            SuggestedItem(
                name: String(localized: "Tape measure", comment: "Demo photo analysis result"),
                quantity: 2,
                description: String(localized: "5 m, yellow case", comment: "Demo photo analysis result"),
                category: "Tools",
                photoIndex: 0
            ),
            SuggestedItem(
                name: String(localized: "Box of wood screws", comment: "Demo photo analysis result"),
                quantity: 1,
                description: String(localized: "Assorted sizes", comment: "Demo photo analysis result"),
                category: "Hardware",
                photoIndex: photos.count > 1 ? 1 : 0
            ),
        ]
    }
}

#if canImport(FoundationModels) && compiler(>=6.4)
@available(iOS 27.0, *)
@Generable
struct PhotoIntakeResponse {
    @Guide(description: "Each distinct kind of object visible, listed once. Identical objects are one entry with a quantity.", .maximumCount(15))
    var items: [PhotoIntakeEntry]
}

@available(iOS 27.0, *)
@Generable
struct PhotoIntakeEntry {
    @Guide(description: "Short item name, as it would appear in a home inventory")
    var name: String
    @Guide(description: "How many of this object are visible", .range(1...999))
    var quantity: Int
    @Guide(description: "One short sentence: material, size, colour, brand or model when visible")
    var description: String
    @Guide(description: "A short general category in English, such as Kitchen, Tools, Electronics or Books")
    var category: String
    @Guide(description: "The number of the photo that shows this object best, starting at 1", .range(1...3))
    var photoNumber: Int
}

/// Apple Intelligence on the iPhone: no network, no account.
@available(iOS 27.0, *)
struct OnDevicePhotoIntakeAnalyzer: PhotoIntakeAnalyzer {
    func suggestItems(in photos: [CGImage], outputLanguage: String) async throws -> [SuggestedItem] {
        guard PhotoIntake.availability == .available else { throw PhotoIntakeError.unavailable }
        let session = LanguageModelSession(instructions: """
            You catalog objects for a home inventory app. Only list objects you can actually see; never invent any. \
            Write the name and description in \(outputLanguage).
            """)
        do {
            let response = try await session.respond(
                generating: PhotoIntakeResponse.self,
                options: GenerationOptions(sampling: .greedy)
            ) {
                "List the objects in these photos for a home inventory. Group identical objects into one entry with a quantity. Never repeat an entry."
                for (index, photo) in photos.enumerated() {
                    "Photo \(index + 1):"
                    Attachment(photo)
                }
            }
            let items = response.content.items.map {
                SuggestedItem(
                    name: $0.name,
                    quantity: $0.quantity,
                    description: $0.description,
                    category: $0.category,
                    photoIndex: $0.photoNumber - 1
                )
            }
            return PhotoIntake.cleaned(items, photoCount: photos.count)
        } catch let error as LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal: throw PhotoIntakeError.refused
            case .exceededContextWindowSize: throw PhotoIntakeError.tooMuchContent
            case .unsupportedLanguageOrLocale: throw PhotoIntakeError.unsupportedLanguage
            case .assetsUnavailable: throw PhotoIntakeError.unavailable
            default: throw PhotoIntakeError.failed
            }
        }
    }
}
#endif
