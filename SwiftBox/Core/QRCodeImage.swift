import CoreImage
import UIKit

/// Generates the QR code on the device. The server's `/v1/qrcode` response
/// depends on its version and on the reverse proxy in front of it; encoding
/// the item URL locally also works in demo mode and offline.
enum QRCodeImage {
    static func make(from text: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard let cgImage = CIContext().createCGImage(output, from: extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
