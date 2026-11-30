import CoreImage
import Testing
import UIKit
@testable import SwiftBox

@Suite("QR code")
struct QRCodeImageTests {
    @Test func generatedCodeDecodesBackToTheItemURL() throws {
        let url = "https://homebox.local/item/E40CE38B-B038-419F-A4D4-4CAB9F9D3091"
        let image = try #require(QRCodeImage.make(from: url))
        #expect(image.size.width > 0)
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                               options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let ciImage = try #require(CIImage(image: image))
        let features = detector.features(in: ciImage) as? [CIQRCodeFeature] ?? []
        #expect(features.first?.messageString == url)
    }
}
