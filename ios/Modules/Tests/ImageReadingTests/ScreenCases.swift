import BankNotifications
import Core
import Foundation
import Testing
@testable import ImageReading

/// Made-up screens and receipts. Every name, number and shop here is invented: never add a real screenshot.
struct ScreenCase: Sendable, CustomTestStringConvertible {
    var name: String
    var lines: [Line]
    var expect: Expect

    /// One printed line: a left and an optional right part, and a size next to normal text.
    struct Line: Sendable, ExpressibleByStringLiteral {
        var left: String
        var right: String?
        var size = 1.0

        init(_ left: String, _ right: String? = nil, size: Double = 1) {
            self.left = left
            self.right = right
            self.size = size
        }

        init(stringLiteral value: String) { self.init(value) }
    }

    enum Expect: Sendable {
        case paid(Int64, Currency = .vnd, payee: String? = nil, income: Bool = false)
        /// The user has to choose, from at least these.
        case ask([Int64])
        /// The amount is read, but the app must not log it without asking.
        case doubt(Int64, ImagePayment.Doubt)
        case list([Int64])
        case nothing
        case oneTimeCode
    }

    var testDescription: String { name }

    /// The lines as the recognizer would return them for a tall phone screen.
    var pieces: [TextPiece] {
        lines.enumerated().flatMap { i, line -> [TextPiece] in
            let y = 0.08 + Double(i) * 0.034, height = 0.018 * line.size
            var made = [TextPiece(line.left, x: 0.05, y: y - height / 2, width: Double(line.left.count) * 0.018, height: height)]
            if let right = line.right {
                let width = Double(right.count) * 0.018
                made.append(TextPiece(right, x: 0.95 - width, y: y - height / 2, width: width, height: height))
            }
            return made
        }
    }

    /// 25 December 2026, 15:00 in Vietnam.
    static let zone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    static let now = CalendarDay(year: 2026, month: 12, day: 25)!.date(hour: 15, in: zone)!

    static let all: [ScreenCase] = transfers + receipts + histories + others

    static let transfers: [ScreenCase] = [
        .init(name: "transfer, headline amount, fee and balance", lines: [
            Line("Chuyển tiền thành công", size: 1.3), Line("-2.500.000 VND", size: 1.8),
            Line("Người nhận", "NGUYEN VAN MAU"), Line("Nội dung", "tien nha thang 12"),
            Line("Phí giao dịch", "3.300 VND"), Line("Số dư sau giao dịch", "9.800.000 VND"),
            Line("Mã giao dịch", "FT26350123456"), Line("Thời gian", "12:45 24/12/2026"),
        ], expect: .paid(2_500_000, payee: "NGUYEN VAN MAU")),
        .init(name: "transfer, labels above values", lines: [
            "Giao dịch thành công", "Số tiền", "185.000 VND", "Tên người nhận", "Quán Cơm Mẫu", "Đến tài khoản", "0123 456 789",
            "Số dư khả dụng", "4.320.000 VND", "Nội dung", "an trua", "25/12/2026 12:10:33",
        ], expect: .paid(185_000, payee: "Quán Cơm Mẫu")),
        .init(name: "transfer, balance is larger and comes first", lines: [
            Line("Số dư", "12.000.000 đ"), Line("Chuyển khoản thành công"), Line("64.000 đ", size: 1.8), Line("Phí", "Miễn phí"),
            Line("Ngày giao dịch", "25/12/2026"),
        ], expect: .paid(64_000)),
        .init(name: "transfer without Vietnamese marks", lines: [
            Line("GIAO DICH THANH CONG"), Line("So tien:", "1,250,000 VND"), Line("Phi:", "0 VND"), Line("So du:", "2,000,000 VND"),
            Line("Ngay gio:", "24-12-2026 08:15"),
        ], expect: .paid(1_250_000)),
        .init(name: "amount and total with fee", lines: [
            Line("Giao dịch thành công"), Line("Số tiền chuyển", "500.000 đ"), Line("Phí chuyển tiền", "5.500 đ"),
            Line("Tổng thanh toán", "505.500 đ"), Line("Thời gian", "09:30 25/12/2026"),
        ], expect: .paid(505_500)),
        .init(name: "wallet payment", lines: [
            Line("Thanh toán thành công", size: 1.3), Line("64.000đ", size: 1.8), Line("Dịch vụ", "Xe máy công nghệ"),
            Line("Nguồn tiền", "Ví điện tử"), Line("Phí", "Miễn phí"), Line("Số dư ví", "120.000đ"),
        ], expect: .paid(64_000, payee: "Xe máy công nghệ")),
        .init(name: "amount in the message, account numbers, amount in words", lines: [
            Line("Giao dịch thành công!", size: 1.3), Line("50,000 VND", size: 1.8), Line("Năm mươi nghìn đồng"), Line("10:20 Thứ Sáu 25/12/2026"),
            Line("Tên người thụ hưởng", "PHAM THI MAU"), Line("Tài khoản thụ hưởng", "0123456789"), Line("Mã giao dịch", "9876543210"),
            Line("Nội dung", "tra 50k con no 200k"),
        ], expect: .paid(50_000, payee: "PHAM THI MAU")),
        .init(name: "English transfer", lines: [
            Line("Transfer successful"), Line("VND 350,000", size: 1.8), Line("To", "TRAN THI MAU"), Line("Fee", "VND 0"),
            Line("Available balance", "VND 7,000,000"), Line("Date", "24 Dec 2026, 18:20"),
        ], expect: .paid(350_000, payee: "TRAN THI MAU")),
        .init(name: "money received", lines: [
            Line("Nhận tiền thành công"), Line("+300.000 đ", size: 1.8), Line("Người chuyển", "LE VAN MAU"), Line("Thời gian", "10:00 25/12/2026"),
        ], expect: .paid(300_000, payee: "LE VAN MAU", income: true)),
        .init(name: "failed transfer", lines: [
            Line("Giao dịch không thành công"), Line("-90.000 VND", size: 1.8), Line("Thời gian", "10:00 25/12/2026"),
        ], expect: .doubt(90_000, .notCompleted)),
        .init(name: "transfer in progress", lines: [
            Line("Đang xử lý"), Line("Số tiền", "90.000 VND"), Line("Thời gian", "10:00 25/12/2026"),
        ], expect: .doubt(90_000, .notCompleted)),
        .init(name: "a help line about failures on a paid screen", lines: [
            Line("Thanh toán thành công"), Line("Số tiền", "90.000 VND"), Line("Nếu giao dịch bị từ chối, vui lòng gọi tổng đài"),
        ], expect: .paid(90_000)),
        .init(name: "not confirmed yet", lines: [
            Line("Chuyển tiền"), Line("Số tiền", "90.000 VND"), Line("Người nhận", "LE VAN MAU"), Line("Ngày", "25/12/2026"), Line("Xác nhận"),
        ], expect: .doubt(90_000, .notCompleted)),
        .init(name: "wallet top-up", lines: [
            Line("Giao dịch thành công"), Line("Nạp tiền vào ví"), Line("Số tiền", "500.000đ"),
        ], expect: .doubt(500_000, .ownMoney)),
        .init(name: "two figures with no label", lines: [
            Line("Giao dịch thành công"), Line("150.000 đ"), Line("165.000 đ"), Line("25/12/2026"),
        ], expect: .ask([150_000, 165_000])),
    ]

    static let receipts: [ScreenCase] = [
        .init(name: "cafe with cash and change", lines: [
            Line("QUÁN CÀ PHÊ MẪU", size: 1.4), "12 Đường Số 7, Quận 3", Line("Bạc xỉu", "35.000"), Line("Trà đào", "40.000"),
            Line("Tổng cộng:", "75.000"), Line("Tiền khách đưa:", "100.000"), Line("Tiền thối lại:", "25.000"),
        ], expect: .paid(75_000, payee: "QUÁN CÀ PHÊ MẪU")),
        .init(name: "supermarket with tax", lines: [
            Line("SIÊU THỊ MẪU AN", size: 1.4), "HÓA ĐƠN BÁN LẺ", "Ngày: 24/12/2026 19:05", Line("Sữa tươi 1L x2", "64.000"),
            Line("Gạo 5kg", "145.000"), Line("Tạm tính", "209.000"), Line("Thuế VAT 8%", "16.720"), Line("Tổng thanh toán", "225.720 đ"),
        ], expect: .paid(225_720, payee: "SIÊU THỊ MẪU AN")),
        .init(name: "restaurant with discount", lines: [
            Line("NHÀ HÀNG MẪU XANH", size: 1.4), Line("Bàn 05 - 4 khách"), Line("Lẩu hải sản", "650.000"), Line("Mực nướng", "600.000"),
            Line("Thành tiền", "1.250.000"), Line("Giảm giá 10%", "-125.000"), Line("Tổng cộng (đã gồm VAT)", "1.125.000 VND"),
        ], expect: .paid(1_125_000, payee: "NHÀ HÀNG MẪU XANH")),
        .init(name: "total, member discount, then what is left to pay", lines: [
            Line("CỬA HÀNG MẪU", size: 1.4), Line("Tổng cộng", "286.000"), Line("Giảm giá thành viên", "-10.000"),
            Line("Khách phải trả", "276.000"), Line("Điểm tích lũy", "2.760"),
        ], expect: .paid(276_000)),
        .init(name: "total, discount, then a short label", lines: [
            Line("CỬA HÀNG MẪU", size: 1.4), Line("Tổng cộng", "286.000"), Line("Giảm giá", "10.000"), Line("Thanh toán", "276.000"),
        ], expect: .paid(276_000)),
        .init(name: "discount after the total", lines: [
            Line("CỬA HÀNG MẪU", size: 1.4), Line("Tổng cộng", "286.000"), Line("Giảm giá", "10.000"), Line("Còn lại", "276.000"),
        ], expect: .ask([286_000, 276_000])),
        .init(name: "electricity bill", lines: [
            Line("HÓA ĐƠN TIỀN ĐIỆN"), "Kỳ: tháng 11/2026", Line("Điện tiêu thụ", "312 kWh"), Line("Tiền điện", "782.700"),
            Line("Thuế GTGT 8%", "62.616"), Line("Tổng tiền thanh toán:", "845.316 đ"),
        ], expect: .paid(845_316)),
        .init(name: "English cafe", lines: [
            Line("SAMPLE CORNER CAFE", size: 1.4), Line("Flat white", "$5.50"), Line("Muffin", "$5.50"), Line("Subtotal", "$11.00"),
            Line("Tax", "$1.50"), Line("Total", "$12.50"), Line("Cash", "$20.00"), Line("Change", "$7.50"),
        ], expect: .paid(1_250, .usd, payee: "SAMPLE CORNER CAFE")),
        .init(name: "total with no thousands marks", lines: [
            Line("TIỆM BÁNH MẪU"), Line("Bánh mì", "25000"), Line("Tổng", "25000"),
        ], expect: .paid(25_000)),
        .init(name: "no total on the receipt", lines: [
            Line("TIỆM BÁNH MẪU"), Line("Bánh mì", "25.000"), Line("Sữa đậu", "15.000"),
        ], expect: .ask([25_000, 15_000])),
        .init(name: "two different totals", lines: [
            Line("TIỆM BÁNH MẪU"), Line("Tổng cộng", "125.000"), Line("Tổng cộng", "135.000"),
        ], expect: .ask([125_000, 135_000])),
    ]

    static let histories: [ScreenCase] = [
        .init(name: "history, name beside, time below, day headers, running balance", lines: [
            "Lịch sử giao dịch", Line("Tổng chi tháng 12", "5.000.000 đ"), "Hôm nay",
            Line("Quán Cơm Mẫu", "-85.000 đ"), Line("12:10", "Số dư: 4.320.000 đ"),
            Line("Lương tháng 12", "+15.000.000 đ"), Line("09:00", "Số dư: 4.405.000 đ"),
            "24/12/2026", Line("Siêu Thị Mẫu An", "-225.720 đ"), Line("19:05", "Số dư: 1.200.000 đ"),
        ], expect: .list([85_000, 15_000_000, 225_720])),
        .init(name: "wallet history without signs", lines: [
            "Lịch sử", Line("Xe máy công nghệ", "32.000đ"), "08:15 - 25/12/2026", Line("Trà Sữa Mẫu", "55.000đ"), "15:20 - 24/12/2026",
        ], expect: .list([32_000, 55_000])),
        .init(name: "history with two lines above each amount", lines: [
            "25/12/2026 10:15", "THANH TOAN QR QUAN COM MAU", "-45.000 VND", "24/12/2026 20:40", "CHUYEN TIEN AN UONG", "-120.000 VND",
            "24/12/2026 08:05", "MUA SAM CUA HANG MAU", "-310.000 VND",
        ], expect: .list([45_000, 120_000, 310_000])),
        .init(name: "English history", lines: [
            "Transactions", "Today", Line("Sample Cafe", "- 55,000 VND"), "08:30", Line("Sample Taxi", "- 92,000 VND"), "07:45",
        ], expect: .list([55_000, 92_000])),
    ]

    static let others: [ScreenCase] = [
        .init(name: "one-time code", lines: ["Mã OTP của bạn là 482913", Line("Số tiền", "90.000 VND")], expect: .oneTimeCode),
        .init(name: "no money", lines: ["Ảnh đi chơi", "Tháng 12"], expect: .nothing),
        .init(name: "price in an ad", lines: ["Mua sắm cuối năm", "Chỉ 99.000đ"], expect: .doubt(99_000, .unsure)),
        .init(name: "cart that is not paid", lines: [
            "Giỏ hàng", Line("Áo thun", "199.000đ"), Line("Tổng thanh toán", "215.000đ"), "Đặt hàng",
        ], expect: .doubt(215_000, .notCompleted)),
    ]
}
