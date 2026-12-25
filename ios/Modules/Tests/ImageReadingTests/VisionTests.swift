#if canImport(Vision) && canImport(CoreText)
import CoreGraphics
import CoreText
import Core
import Foundation
import ImageIO
import Testing
@testable import ImageReading

/// Draws the made-up screens at iPhone size and reads them with Vision, in light and dark colors.
/// The Simulator does not show the iOS 27 misreadings reported on real iPhones, so a pass here says the way from
/// picture to payment works, not how well a phone reads.
@Suite struct VisionTests {
    @Test func readsTheDrawnScreens() async throws {
        var right = 0, all = 0
        var misses: [String] = [], silent: [String] = []
        for isDark in [false, true] {
            for screen in ScreenCase.all {
                let image = try #require(screen.draw(isDark: isDark))
                let result = ScreenReader(timeZone: ScreenCase.zone).read(try await TextScanner.pieces(in: image), now: ScreenCase.now)
                all += 1
                guard let problem = mismatch(result, screen, comparesNames: false) else { right += 1; continue }
                misses.append("\(screen.name) (\(isDark ? "dark" : "light")): \(problem)")
                if case .payments(let found, _) = result, found.count == 1, found[0].isClear { silent.append(screen.name) }
            }
        }
        // The CI workflow shows these lines on the run page.
        print("IMAGES: \(right) of \(all) drawn screens read right, \(silent.count) logged wrong without asking")
        misses.prefix(8).forEach { print("IMAGES: miss: \($0)") }
        // Asking too often is a nuisance; a wrong amount logged without asking must not happen.
        #expect(silent.isEmpty)
        #expect(Double(right) / Double(all) >= 0.8)
    }

    @Test func aPictureFileGoesAllTheWay() async throws {
        let image = try #require(ScreenCase.receipts[0].draw())
        let data = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, nil)
        #expect(CGImageDestinationFinalize(file))
        guard case .payments(let found, _) = try await TextScanner.read(data as Data) else { Issue.record("nothing read"); return }
        #expect(found.first?.money == Money(minor: 75_000, currency: .vnd))
        await #expect(throws: TextScanner.Failure.self) { _ = try await TextScanner.read(Data("not an image".utf8)) }
    }
}

private extension ScreenCase {
    /// Three pixels to a point, like a screenshot.
    func draw(isDark: Bool = false) -> CGImage? {
        let width = 1_170, row = 100, top = 200
        let height = max(2_532, top + (lines.count + 1) * row)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let paper = isDark ? 0.08 : 1, ink = isDark ? 0.95 : 0.1
        context.setFillColor(CGColor(red: paper, green: paper, blue: paper, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        func draw(_ text: String, size: Double, y: Int, fromRight: Bool) {
            let font = CTFontCreateUIFontForLanguage(.system, 48 * size, "vi" as CFString)
                ?? CTFontCreateWithName("Helvetica" as CFString, 48 * size, nil)
            let style = [kCTFontAttributeName: font,
                         kCTForegroundColorAttributeName: CGColor(red: ink, green: ink, blue: ink, alpha: 1)] as CFDictionary
            guard let string = CFAttributedStringCreate(nil, text as CFString, style) else { return }
            let line = CTLineCreateWithAttributedString(string)
            let length = CTLineGetTypographicBounds(line, nil, nil, nil)
            context.textPosition = CGPoint(x: fromRight ? Double(width) - 48 - length : 48, y: Double(y))
            CTLineDraw(line, context)
        }
        draw("9:41", size: 0.9, y: height - 90, fromRight: false)
        for (i, line) in lines.enumerated() {
            let y = height - top - i * row
            draw(line.left, size: line.size, y: y, fromRight: false)
            if let right = line.right { draw(right, size: line.size, y: y, fromRight: true) }
        }
        return context.makeImage()
    }
}
#endif
