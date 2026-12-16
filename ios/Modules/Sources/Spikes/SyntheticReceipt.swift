import Core
import CoreGraphics
import CoreText
import Foundation

/// Made-up receipts and transfer screenshots drawn as images, so OCR can be measured on CI
/// with no real photos. Every name, number and shop here is invented.
public struct SyntheticReceipt: Sendable, Identifiable {
    /// A printed line: a label on the left, an optional amount on the right.
    public struct Line: Sendable {
        public var left: String
        public var right: String?
        public var size: CGFloat

        public init(_ left: String, _ right: String? = nil, size: CGFloat = 26) {
            self.left = left
            self.right = right
            self.size = size
        }
    }

    public var id: String
    public var lines: [Line]
    public var expected: Money

    public init(id: String, lines: [Line], expected: Money) {
        self.id = id
        self.lines = lines
        self.expected = expected
    }

    /// Black text on white, 760 pixels wide, like a phone photo of a receipt after cropping.
    public func render(width: Int = 760) -> CGImage? {
        let lineHeight = 46
        let height = 80 + lines.count * lineHeight
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        for (i, line) in lines.enumerated() {
            let baseline = CGFloat(height - 50 - i * lineHeight)
            let font = CTFontCreateUIFontForLanguage(.system, line.size, "vi" as CFString)
                ?? CTFontCreateWithName("Helvetica" as CFString, line.size, nil)
            draw(line.left, font: font, x: 30, baseline: baseline, in: ctx)
            if let right = line.right {
                let w = textWidth(right, font: font)
                draw(right, font: font, x: CGFloat(width) - 30 - w, baseline: baseline, in: ctx)
            }
        }
        return ctx.makeImage()
    }

    private func attributed(_ text: String, font: CTFont) -> CFAttributedString {
        let black = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
        let attrs = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: black] as CFDictionary
        return CFAttributedStringCreate(nil, text as CFString, attrs)
    }

    private func textWidth(_ text: String, font: CTFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed(text, font: font)), nil, nil, nil))
    }

    private func draw(_ text: String, font: CTFont, x: CGFloat, baseline: CGFloat, in ctx: CGContext) {
        ctx.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(CTLineCreateWithAttributedString(attributed(text, font: font)), ctx)
    }
}

extension SyntheticReceipt {
    private static func vnd(_ minor: Int64) -> Money { Money(minor: minor, currency: .vnd) }

    /// Four receipts, three transfer screenshots, one bill and one English receipt.
    public static let samples: [SyntheticReceipt] = [
        SyntheticReceipt(id: "cafe", lines: [
            Line("QUÁN CÀ PHÊ SÁNG SỚM", size: 30), Line("12 Đường Số 7, Quận 3"),
            Line("Bạc xỉu", "35.000"), Line("Trà đào cam sả", "40.000"),
            Line("Tổng cộng:", "75.000"), Line("Tiền khách đưa:", "100.000"), Line("Tiền thối lại:", "25.000"),
            Line("Cảm ơn quý khách!"),
        ], expected: vnd(75_000)),
        SyntheticReceipt(id: "market", lines: [
            Line("SIÊU THỊ MINH AN", size: 30), Line("HÓA ĐƠN BÁN LẺ"),
            Line("Sữa tươi 1L x2", "64.000"), Line("Gạo thơm 5kg", "145.000"), Line("Trứng gà (10)", "38.000"),
            Line("Rau cải", "18.500"), Line("Tạm tính", "265.500"), Line("Thuế VAT 8%", "21.240"),
            Line("Tổng thanh toán", "286.740 đ"),
        ], expected: vnd(286_740)),
        SyntheticReceipt(id: "restaurant", lines: [
            Line("NHÀ HÀNG BIỂN XANH", size: 30), Line("Bàn 05 - 4 khách"),
            Line("Lẩu hải sản", "650.000"), Line("Mực nướng", "280.000"), Line("Bia (6)", "320.000"),
            Line("Thành tiền", "1.250.000"), Line("Giảm giá 10%", "-125.000"),
            Line("Tổng cộng (đã gồm VAT)", "1.125.000 VND"),
        ], expected: vnd(1_125_000)),
        SyntheticReceipt(id: "transfer-no-label", lines: [
            Line("Chuyển tiền thành công", size: 30), Line("-2.500.000 VND", size: 40),
            Line("Người nhận", "NGUYEN VAN AN"), Line("Ngân hàng", "Ngân hàng Mẫu"),
            Line("Nội dung", "tien nha thang 12"), Line("Phí giao dịch", "0 VND"),
            Line("Mã giao dịch", "FT26350123456"),
        ], expected: vnd(2_500_000)),
        SyntheticReceipt(id: "transfer-label", lines: [
            Line("Giao dịch thành công", size: 30), Line("Số tiền", "185.000 VND"),
            Line("Đến tài khoản", "0123 456 789"), Line("Nội dung", "an trua"),
            Line("Số dư khả dụng", "4.320.000 VND"), Line("Thời gian", "12:45 16/12/2026"),
        ], expected: vnd(185_000)),
        SyntheticReceipt(id: "ewallet", lines: [
            Line("Thanh toán thành công", size: 30), Line("64.000đ", size: 40),
            Line("Dịch vụ", "Xe máy công nghệ"), Line("Nguồn tiền", "Ví điện tử"),
            Line("Phí", "Miễn phí"),
        ], expected: vnd(64_000)),
        SyntheticReceipt(id: "electricity", lines: [
            Line("HÓA ĐƠN TIỀN ĐIỆN", size: 30), Line("Kỳ: tháng 11/2026"),
            Line("Điện tiêu thụ", "312 kWh"), Line("Tiền điện", "782.700"), Line("Thuế GTGT 8%", "62.616"),
            Line("Tổng tiền thanh toán:", "845.316 đ"),
        ], expected: vnd(845_316)),
        SyntheticReceipt(id: "english", lines: [
            Line("CORNER CAFE", size: 30), Line("Flat white", "$5.50"), Line("Muffin", "$5.50"),
            Line("Subtotal", "$11.00"), Line("Tax", "$1.50"), Line("Total", "$12.50"),
        ], expected: Money(minor: 1_250, currency: .usd)),
    ]
}
