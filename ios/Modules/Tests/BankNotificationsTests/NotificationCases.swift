import Foundation
@testable import BankNotifications

/// One notification and what the rules should make of it.
///
/// Every digit, amount, date and shop here is made up. `confirmed` marks a layout seen in a real
/// notification; all the others are only our guess at how a bank may word it, so they prove the
/// rules and not that bank's support.
struct NotificationCase: Sendable, CustomStringConvertible {
    let name: String
    var title = ""
    let body: String
    var app = ""
    var confirmed = false
    /// Written by `summary(of:)`.
    let expected: String
    var description: String { name }

    /// All cases arrive on 2 January 2027 at 15:00 in Vietnam.
    static let zone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt
    static let receivedAt = CalendarDay(year: 2027, month: 1, day: 2)?.date(hour: 15, in: zone) ?? .distantPast

    var notification: IncomingNotification {
        IncomingNotification(title: title, body: body, app: app, receivedAt: Self.receivedAt)
    }
}

/// "statement 1234 12000000 min 600000 due 2027-01-20", with " ?" at the end when a review is needed.
func summary(of result: NotificationReadResult) -> String {
    let text: String
    switch result.reading {
    case .statement(let s):
        text = "statement \(s.last4 ?? "-") \(s.balance.minor) min \(s.minimum.map { "\($0.minor)" } ?? "-") due \(s.dueDate)"
    case .transaction(let t):
        text = "\(t.direction.rawValue) \(t.money.minor) \(t.money.currency) \(t.last4 ?? "-") \(t.merchant ?? "-")"
    case .cardPayment(let p):
        text = "repaid \(p.last4 ?? "-") \(p.money.minor)"
    case .ignored(let reason):
        text = "ignored \(reason.rawValue)"
    case .unclear:
        text = "unclear"
    }
    return text + (result.needsReview ? " ?" : "")
}

let statementCases: [NotificationCase] = [
    .init(name: "HSBC, English", title: "Credit card statement summary",
          body: "Statement date 28-12-2026 of your HSBC credit card X1234\nStatement balance: VND12,000,000\n"
            + "Min payment: VND600,000\nDue date: 20-01-2027", app: "HSBC Vietnam", confirmed: true,
          expected: "statement 1234 12000000 min 600000 due 2027-01-20"),
    .init(name: "HSBC on one line",
          body: "Statement date 28-12-2026 of your HSBC credit card X1234 Statement balance: VND12,000,000 "
            + "Min payment: VND600,000 Due date: 20-01-2027", confirmed: true,
          expected: "statement 1234 12000000 min 600000 due 2027-01-20"),
    .init(name: "HSBC, nothing owed",
          body: "Statement date 28-12-2026 of your HSBC credit card X1234 Statement balance: VND0 Min payment: VND0 Due date: 20-01-2027",
          confirmed: true, expected: "statement 1234 0 min 0 due 2027-01-20"),
    .init(name: "Vietnamese with marks",
          body: "Sao kê thẻ tín dụng *5678 kỳ 12/2026. Dư nợ sao kê: 8.500.000 VND. Thanh toán tối thiểu: 425.000 VND. Hạn thanh toán: 15/01/2027.",
          expected: "statement 5678 8500000 min 425000 due 2027-01-15 ?"),
    .init(name: "Vietnamese without marks, no year",
          body: "The TD x5678: ngay sao ke 26/12, du no 8,500,000VND, toi thieu 425,000VND, den han 15/01",
          expected: "statement 5678 8500000 min 425000 due 2027-01-15 ?"),
    .init(name: "Minimum named before the balance",
          body: "Sao ke the tin dung ****5678. So tien thanh toan toi thieu 425,000 VND, tong du no 8,500,000 VND. Han thanh toan 15/01/2027",
          expected: "statement 5678 8500000 min 425000 due 2027-01-15 ?"),
    .init(name: "Month by name, US dollars",
          body: "Your credit card ending 9012 statement: total amount due USD 1,250.40, minimum payment USD 35.00, payment due date 18 Jan 2027",
          expected: "statement 9012 125040 min 3500 due 2027-01-18 ?"),
    .init(name: "Minimum named first, English",
          body: "Credit card statement 5678. Minimum amount due: VND 425,000. Statement balance: VND 8,500,000. Due date: 15/01/2027",
          expected: "statement 5678 8500000 min 425000 due 2027-01-15 ?"),
    .init(name: "Short label for the due date",
          body: "Sao kê thẻ tín dụng T12/2026 thẻ x1234: dư nợ 5.000.000 VND, thanh toán tối thiểu 250.000 VND, hạn 15/01/2027",
          expected: "statement 1234 5000000 min 250000 due 2027-01-15 ?"),
    .init(name: "The bank owes the user",
          body: "Statement date 28-12-2026 of your HSBC credit card X1234 Statement balance: VND-500,000 Min payment: VND0 Due date: 20-01-2027",
          expected: "unclear"),
    .init(name: "The bank owes the user, CR",
          body: "Statement date 28-12-2026 of your HSBC credit card X1234 Statement balance: VND500,000CR Min payment: VND0 Due date: 20-01-2027",
          expected: "unclear"),
    .init(name: "Statement without a due date", body: "Sao kê thẻ tín dụng 5678: dư nợ 8.500.000 VND", expected: "unclear"),
    .init(name: "Minimum above the balance is a misread",
          body: "Sao ke the tin dung x5678. Du no: 400,000 VND. Toi thieu: 8,500,000 VND. Han thanh toan: 15/01/2027", expected: "unclear"),
    .init(name: "Statement ready, no numbers", body: "Your credit card statement is ready. Open the app to view it.",
          expected: "ignored notice"),
]

let movementCases: [NotificationCase] = [
    .init(name: "Signed debit with a balance after it",
          body: "SD TK 0011223344 -45,000VND luc 02-01-2027 14:58:10. SD 2,345,000VND. Ref MBVCB.123456.CA PHE",
          expected: "spent 45000 VND - -"),
    .init(name: "Signed credit", body: "TK xxx7788 | GD: +5,000,000VND 02/01/27 14:55 | SD: 7,345,000VND | ND: LUONG THANG 12",
          expected: "received 5000000 VND 7788 -"),
    .init(name: "Card purchase in Vietnamese", body: "Thẻ tín dụng *5678 vừa chi tiêu 189.000 VND tại QUAN PHO SO 8 lúc 14:50 02/01/2027. Hạn mức còn lại 41.000.000 VND",
          expected: "spent 189000 VND 5678 QUAN PHO SO 8"),
    .init(name: "Techcombank card, the amount in the title and again in the body", title: "- VND 45,000",
          body: "Thẻ 4 .... .... 3391\nChi tiêu: - VND 45,000 vào 02/01/2027 lúc 14:59:20 tại PAYOO*TIEMHOAMAI_0418...",
          app: "Techcombank", confirmed: true, expected: "spent 45000 VND 3391 PAYOO*TIEMHOAMAI_0418"),
    .init(name: "Techcombank card, cut with one ellipsis sign", title: "- VND 45,000",
          body: "Thẻ 4 .... .... 3391\nChi tiêu: - VND 45,000 vào 02/01/2027 lúc 14:59:20 tại\nPAYOO*TIEMHOAMAI_0418…",
          app: "Techcombank", expected: "spent 45000 VND 3391 PAYOO*TIEMHOAMAI_0418"),
    .init(name: "The same amount twice, no sign", title: "Chi tiêu 45.000 VND", body: "Thẻ *5678 chi tiêu 45.000 VND tại PHO SO 8",
          expected: "spent 45000 VND 5678 PHO SO 8"),
    .init(name: "The same amount out and back in", body: "TK xxx7788 -45,000 VND, TK xxx9900 +45,000 VND", expected: "spent 45000 VND 7788 - ?"),
    .init(name: "Digits after three dots are not a card when a currency follows", body: "Bạn đã nhận được ... 4500 VND từ BAN A",
          expected: "received 4500 VND - -"),
    .init(name: "Card purchase in English", body: "You spent VND 189,000 at PHO SO 8 on 02 Jan 2027 with your card ending 5678.",
          expected: "spent 189000 VND 5678 PHO SO 8"),
    .init(name: "Shopping app charging a card", body: "Đã trừ VND 97.000 vào thẻ 5678 cho đơn hàng của bạn.", app: "Grab",
          expected: "spent 97000 VND 5678 -"),
    .init(name: "Never share your OTP, after a real purchase",
          body: "The 5678 thanh toan 189,000VND tai PHO SO 8 luc 14:50 02/01/2027. Khong chia se OTP cho bat ky ai. Hotline 18001234",
          expected: "spent 189000 VND 5678 PHO SO 8"),
    .init(name: "Refund", body: "Refund of VND 189,000 credited to your card ending 5678", expected: "received 189000 VND 5678 -"),
    .init(name: "Repayment, Vietnamese", body: "Quý khách đã thanh toán thẻ tín dụng *5678 số tiền 8.500.000 VND. Cảm ơn quý khách.",
          expected: "repaid 5678 8500000"),
    .init(name: "Repayment, English", body: "Payment received: VND 8,500,000 for your credit card X5678. Thank you.",
          expected: "repaid 5678 8500000"),
    .init(name: "Paying a shop by credit card is spending",
          body: "Thanh toán thẻ tín dụng *5678 tại SIEU THI A số tiền 320.000 VND", expected: "spent 320000 VND 5678 SIEU THI A"),
    .init(name: "Foreign purchase shows two amounts", body: "You spent USD 12.50 (VND 330,000) at APP STORE with card 5678",
          expected: "spent 1250 USD 5678 APP STORE ?"),
    .init(name: "Balance change with a sign", body: "Số dư thay đổi: -45.000 VND lúc 14:50 02/01/2027", expected: "spent 45000 VND - -"),
    .init(name: "Money received from a friend", body: "Bạn đã nhận được 100.000đ từ BAN A", app: "MoMo", expected: "received 100000 VND - -"),
    .init(name: "Shop whose name looks like an ad", body: "Thẻ *5678 chi tiêu 52.000 VND tại WIN MART lúc 14:50", expected: "spent 52000 VND 5678 WIN MART"),
    .init(name: "Spaced minus after an account", body: "TK 1234567(VND) - 45,000 luc 14:50 02/01/2027. So du 1,234,567. GD: AN TRUA",
          expected: "spent 45000 VND - -"),
    .init(name: "Spaced minus on its own line", body: "- VND 45,000\nTài khoản: 1903 6789\nSố dư: VND 1,234,567\nAN TRUA",
          expected: "spent 45000 VND - -"),
    .init(name: "Bank name after 'tại' and then a sign", body: "TK120xxx123 tại NGAN HANG A +500,000VND vào 14:50 02/01/2027. Số dư:1,234,567VND",
          expected: "received 500000 VND - NGAN HANG A"),
    .init(name: "Has just paid", body: "Bạn vừa thanh toán 45.000đ cho QUAN AN A", app: "MoMo", expected: "spent 45000 VND - -"),
    .init(name: "Bill paid", body: "Thanh toán hóa đơn điện 512.000đ thành công", expected: "spent 512000 VND - -"),
    .init(name: "Salary", body: "Lương tháng 12 đã vào tài khoản: 20.000.000 VND", expected: "received 20000000 VND - -"),
    .init(name: "Thanks for a repayment", body: "Cảm ơn Quý khách đã thanh toán 5,000,000 VND cho thẻ tín dụng x1234", expected: "repaid 1234 5000000"),
    .init(name: "Date before the currency", body: "On 02/01/2027 VND 189,000 was spent at PHO SO 8 with card ending 5678",
          expected: "spent 189000 VND 5678 PHO SO 8"),
    .init(name: "Card digits before the currency", body: "You spent on card ending 5678 VND 189,000 at PHO SO 8",
          expected: "spent 189000 VND 5678 PHO SO 8"),
    .init(name: "Time before the currency", body: "TK xxx7788 14:50 VND -189,000. SD VND 2,345,000", expected: "spent 189000 VND 7788 -"),
    .init(name: "Date after the currency", body: "TK xxx7788 GD -45,000 VND 02/01/2027 14:50", expected: "spent 45000 VND 7788 -"),
    .init(name: "Reference before the currency", body: "Ref 123456 VND 189,000 debited from your account x7788",
          expected: "spent 189000 VND 7788 -"),
    .init(name: "Transfer received", body: "Bạn vừa nhận chuyển khoản 500.000đ", expected: "received 500000 VND - -"),
    .init(name: "Transfer to the user", body: "BAN A đã chuyển khoản cho bạn 500.000đ", expected: "received 500000 VND - - ?"),
    .init(name: "Transfer to the user, English", body: "FRIEND A transferred VND 500,000 to you", expected: "received 500000 VND - - ?"),
    .init(name: "A dash is not a minus", body: "Nhận tiền thành công - 500.000đ", expected: "received 500000 VND - -"),
    .init(name: "Wallet payment", body: "Thanh toán thành công 45.000đ cho QUAN AN A", app: "MoMo", expected: "spent 45000 VND - -"),
    .init(name: "Fee on its own", body: "TK xxx7788 bị trừ phí SMS 11.000 VND", expected: "spent 11000 VND 7788 -"),
    .init(name: "Short amount", body: "Bạn đã nhận được 500K từ BAN A", expected: "received 500000 VND - -"),
    .init(name: "Amount in millions", body: "Bạn đã nhận được 1,2 triệu từ BAN A", expected: "received 1200000 VND - -"),
    .init(name: "Approved with Smart OTP", body: "Giao dịch xác thực bằng Smart OTP. Thẻ *5678 chi tiêu 500.000 VND tại SAN A",
          expected: "spent 500000 VND 5678 SAN A"),
    .init(name: "Warning with a hotline in the same sentence",
          body: "The 5678 thanh toan 189,000VND tai PHO SO 8. Khong chia se OTP cho bat ky ai, hotline 18001234",
          expected: "spent 189000 VND 5678 PHO SO 8"),
    .init(name: "Purchase that also shows the debt", body: "Thẻ tín dụng *5678 chi tiêu 189.000 VND. Dư nợ: 5.000.000 VND. Hạn thanh toán: 15/01/2027",
          expected: "spent 189000 VND 5678 - ?"),
    .init(name: "Repayment that names the paying account",
          body: "Quý khách đã thanh toán thẻ tín dụng *5678 từ tài khoản 0011223344 số tiền 8.500.000 VND", expected: "repaid 5678 8500000"),
    .init(name: "Repayment seen from the paying account", body: "TK xxx7788 -8,500,000VND. ND: thanh toan the tin dung",
          expected: "repaid - 8500000"),
    .init(name: "Card payment to a shop is not a repayment", body: "Your credit card payment of VND 320,000 to SHOP A with card 5678",
          expected: "spent 320000 VND 5678 - ?"),
    .init(name: "Unknown currency goes to the user", body: "You paid HKD 120.00 at SHOP A", expected: "unclear"),
    .init(name: "No currency goes to the user", body: "Bạn vừa thanh toán 45.000 tại PHO SO 8", expected: "unclear"),
    .init(name: "Paid, with a voucher as a gift", body: "Thanh toán thành công 45.000đ, bạn nhận 1 voucher", expected: "unclear"),
    .init(name: "Refund of a failed payment", body: "Giao dịch thất bại, đã hoàn tiền 189.000 VND", expected: "unclear"),
    .init(name: "Amount with no verb and no sign", body: "TK 0011223344: 500.000 VND", expected: "unclear"),
]

let ignoredCases: [NotificationCase] = [
    .init(name: "OTP", body: "Ma OTP cua ban la 482913. Khong chia se ma nay voi bat ky ai.", expected: "ignored oneTimeCode"),
    .init(name: "OTP naming an amount and a shop", body: "482913 là mã OTP cho giao dịch 500.000 VND tại SAN A bằng thẻ *5678",
          expected: "ignored oneTimeCode"),
    .init(name: "OTP after the amount", body: "GD 500,000VND tai SAN A. Ma xac thuc: 482913", expected: "ignored oneTimeCode"),
    .init(name: "English code", body: "Your verification code is 482 913. Do not share this code.", expected: "ignored oneTimeCode"),
    .init(name: "Amount and shop between the word and the code", body: "Ma OTP cho GD 500,000 VND tai SAN A la 482913", expected: "ignored oneTimeCode"),
    .init(name: "Code after an amount", body: "Ma OTP thanh toan 500.000 VND: 482913", expected: "ignored oneTimeCode"),
    .init(name: "Code inside the warning", body: "KHONG chia se ma OTP 482913 cho bat ky ai", expected: "ignored oneTimeCode"),
    .init(name: "Code after the warning", body: "Do not share this code: 482913", expected: "ignored oneTimeCode"),
    .init(name: "Login code", body: "Your login code is 4829", expected: "ignored oneTimeCode"),
    .init(name: "Security code, Vietnamese", body: "Mã bảo mật của bạn: 482913", expected: "ignored oneTimeCode"),
    .init(name: "Discount with a minus", body: "Mã giảm -50.000đ cho đơn từ 299.000đ", expected: "ignored promotion"),
    .init(name: "Bill waiting", body: "Hóa đơn 512.000đ cần thanh toán", expected: "ignored notice"),
    .init(name: "Loan ad", body: "Vay nhanh 50.000.000đ, thanh toán linh hoạt", expected: "ignored promotion"),
    .init(name: "Limit", body: "Hạn mức giao dịch của bạn là 50.000.000 VND", expected: "ignored notice"),
    .init(name: "Balance after a payment", body: "Số dư khả dụng sau giao dịch: 2.345.000 VND", expected: "ignored notice"),
    .init(name: "Ad with an amount", title: "Ưu đãi cuối năm", body: "Hoàn tiền đến 500.000đ khi chi tiêu từ 2.000.000đ. Đăng ký ngay!",
          expected: "ignored promotion"),
    .init(name: "Voucher", body: "Tặng bạn voucher 50K, mua sắm liền tay", expected: "ignored promotion"),
    .init(name: "English ad", body: "Get up to VND 1,000,000 cashback this weekend. Apply now", expected: "ignored promotion"),
    .init(name: "Maintenance", body: "Hệ thống bảo trì từ 23:00 ngày 05/01 đến 02:00 ngày 06/01", expected: "ignored notice"),
    .init(name: "New sign-in", body: "Tài khoản vừa đăng nhập trên thiết bị mới lúc 14:50", expected: "ignored notice"),
    .init(name: "Sign-in notice that names an account, no money", body: "TK 0011223344 vừa đăng nhập trên thiết bị mới", expected: "ignored notice"),
    .init(name: "Bill to pay", body: "Vui lòng thanh toán hoá đơn điện 512.000đ trước ngày 15/01", expected: "ignored notice"),
    .init(name: "Card reminder without a statement goes to the user",
          body: "Thẻ tín dụng *5678 sắp đến hạn 15/01, vui lòng thanh toán 8.500.000 VND", expected: "unclear"),
    .init(name: "Balance only", body: "Số dư khả dụng: 2.345.000 VND", expected: "ignored notice"),
    .init(name: "Declined payment", body: "Giao dịch 189.000 VND tại PHO SO 8 không thành công do không đủ số dư", expected: "ignored failedPayment"),
    .init(name: "No money at all", body: "Chúc mừng năm mới!", expected: "ignored notice"),
    .init(name: "Ad that names the user's card goes to the user", body: "Thẻ *5678: ưu đãi trả góp cho đơn 3.000.000đ", expected: "unclear"),
]
