// Runs the "Add from Photos" prompt on the Mac's Apple Intelligence model,
// to try photos and prompt changes without building the app.
//
//   swiftc -o /tmp/photo-intake-probe scripts/photo-intake-probe.swift
//   /tmp/photo-intake-probe [--language French] photo1.jpg [photo2.jpg photo3.jpg]
//
// Needs macOS 27 or later with Apple Intelligence turned on. Keep the
// instructions, prompt and guides identical to OnDevicePhotoIntakeAnalyzer
// (SwiftBox/Features/PhotoIntake/PhotoIntakeAnalyzer.swift).

import CoreGraphics
import Foundation
import FoundationModels
import ImageIO

@Generable
struct PhotoIntakeResponse {
    @Guide(description: "Each distinct kind of object visible, listed once. Identical objects are one entry with a quantity.", .maximumCount(12))
    var items: [PhotoIntakeEntry]
}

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
}

/// Loads a photo upright and at most 1024 px on its longest side, like the app.
func loadPhoto(_ path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 1024,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

var arguments = Array(CommandLine.arguments.dropFirst())
var language = "English"
if let index = arguments.firstIndex(of: "--language"), arguments.indices.contains(index + 1) {
    language = arguments[index + 1]
    arguments.removeSubrange(index...(index + 1))
}
let photos = arguments.prefix(3).compactMap(loadPhoto)
guard !photos.isEmpty else {
    print("Usage: photo-intake-probe [--language French] photo1.jpg [photo2.jpg photo3.jpg]")
    exit(64)
}

let model = SystemLanguageModel.default
print("Availability: \(model.availability), vision: \(model.capabilities.contains(.vision))")
print("Photos: " + photos.map { "\($0.width)×\($0.height)" }.joined(separator: ", "))

/// A fresh session per photo: each analysis starts with an empty context.
func makeSession() -> LanguageModelSession {
    LanguageModelSession(instructions: """
        You catalog objects for a home inventory app. Only list objects you can actually see; never invent any. \
        Write the name and description in \(language).
        """)
}
let start = ContinuousClock.now
do {
    for (index, photo) in photos.enumerated() {
        let session = makeSession()
        let response = try await session.respond(
            generating: PhotoIntakeResponse.self,
            options: GenerationOptions(sampling: .greedy)
        ) {
            "List the objects in this photo for a home inventory. Group identical objects into one entry with a quantity. Never repeat an entry."
            Attachment(photo)
        }
        for item in response.content.items {
            print("- \(item.quantity) × \(item.name) | \(item.category) | photo \(index + 1) | \(item.description)")
        }
    }
} catch {
    print("Error: \(error)")
}
print("Duration: \(ContinuousClock.now - start)")
