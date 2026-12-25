#if canImport(Vision) && canImport(ImageIO)
import Core
import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Finds the text in an image with Apple's Vision, on the phone. The image is neither kept nor sent anywhere.
public enum TextScanner {
    public enum Failure: Error { case notAnImage }

    /// "vi-VT" is Vision's code for Vietnamese; it needs the accurate level.
    static let languages = ["vi-VT", "en-US"]
    /// The second look at a narrower copy: see `ImageText.merge` for why there are two.
    static let secondWidth = 0.8

    /// The whole way from a picture to the payments in it.
    public static func read(_ data: Data, defaultCurrency: Currency = .vnd, now: Date = Date()) async throws -> ImageReadingResult {
        ScreenReader(defaultCurrency: defaultCurrency).read(try await pieces(in: data), now: now)
    }

    static func pieces(in data: Data) async throws -> [TextPiece] {
        guard let image = image(from: data) else { throw Failure.notAnImage }
        return try await pieces(in: image)
    }

    static func pieces(in image: CGImage) async throws -> [TextPiece] {
        // CGImage is immutable; Vision only reads it.
        nonisolated(unsafe) let image = image
        return try await Task.detached(priority: .userInitiated) {
            let first = try recognize(image)
            guard let narrow = resized(image, width: secondWidth) else { return first }
            return ImageText.merge(first, try recognize(narrow))
        }.value
    }

    static func recognize(_ image: CGImage) throws -> [TextPiece] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let usable = languages.filter(supported.contains)
        if !usable.isEmpty { request.recognitionLanguages = usable }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { found in
            guard let text = found.topCandidates(1).first?.string else { return nil }
            let box = found.boundingBox // from the bottom left
            return TextPiece(text, x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
        }
    }

    /// Upright, and small enough to read quickly. A long scrolling screenshot keeps more pixels, or its text gets too small.
    static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (info[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (info[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, width > 0, height > 0 else { return nil }
        let shape = max(width, height) / min(width, height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(min(max(2_400, shape * 1_100), 8_000)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func resized(_ image: CGImage, width share: Double) -> CGImage? {
        let width = Int(Double(image.width) * share), height = image.height
        guard width > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
#endif
