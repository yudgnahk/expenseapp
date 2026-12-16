import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Spike 3: on-device text recognition with Vision, rebuilt into rows so that a label and
/// its amount on the same printed line ("Tổng cộng ..... 125.000") end up on one line.
public enum ReceiptOCR {
    public struct Result: Sendable {
        public var rows: [String]
        public var languages: [String]
        public var seconds: Double
    }

    /// Vision's language code for Vietnamese is "vi-VT".
    public static let preferredLanguages = ["vi-VT", "en-US"]

    /// Languages the accurate recognizer supports on this OS.
    public static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? []
    }

    public static func recognize(_ image: CGImage, languages: [String] = preferredLanguages) async throws -> Result {
        // CGImage is immutable; Vision only reads it.
        nonisolated(unsafe) let image = image
        return try await Task.detached(priority: .userInitiated) {
            try recognizeSync(image, languages: languages)
        }.value
    }

    static func recognizeSync(_ image: CGImage, languages: [String]) throws -> Result {
        let started = Date()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = Set((try? request.supportedRecognitionLanguages()) ?? [])
        let usable = languages.filter(supported.contains)
        if !usable.isEmpty {
            request.recognitionLanguages = usable
        }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])

        let pieces = (request.results ?? []).compactMap { observation -> Piece? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return Piece(text: text, box: observation.boundingBox)
        }
        return Result(rows: rows(from: pieces), languages: usable, seconds: Date().timeIntervalSince(started))
    }

    struct Piece {
        var text: String
        var box: CGRect // normalized, origin at the bottom left
    }

    /// Groups pieces whose vertical centers are within half a line of each other,
    /// top to bottom, and joins each group left to right.
    static func rows(from pieces: [Piece]) -> [String] {
        let sorted = pieces.sorted { $0.box.midY > $1.box.midY }
        var rows: [[Piece]] = []
        for piece in sorted {
            if let last = rows.last?.last,
               abs(last.box.midY - piece.box.midY) < max(last.box.height, piece.box.height) / 2 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }
    }

    /// Decodes a photo upright and no larger than `maxPixels` on its long side.
    public static func cgImage(from data: Data, maxPixels: Int = 2_400) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
