import UIKit

enum ImageProcessing {
    /// Downscales to `maxDimension` px on the longest side and encodes as JPEG.
    static func jpegData(from image: UIImage, maxDimension: CGFloat = 2048, quality: CGFloat = 0.8) -> Data? {
        resized(image, maxDimension: maxDimension)?.jpegData(compressionQuality: quality)
    }

    /// Downscales to `maxDimension` px on the longest side. The result is
    /// drawn upright, so its `cgImage` needs no orientation.
    static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage? {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxDimension / longest)
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func jpegData(from data: Data) -> Data? {
        UIImage(data: data).flatMap { jpegData(from: $0) }
    }
}
