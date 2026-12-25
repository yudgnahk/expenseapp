import Foundation

/// Words on transfer screens, wallets and receipts, as patterns for folded text (lower case, no Vietnamese marks).
/// To teach the reader a new layout, add its wording here and a made-up screen to `ScreenCases.swift`.
enum ScreenWords {
    /// What the words beside a number say about it.
    enum Role: Equatable {
        /// The amount paid; a lower rank wins over a higher one.
        case paid(rank: Int)
        /// Taken off a total. After the total, it leaves two figures that may have been paid.
        case discount
        /// A tax, a fee or a tip. After a total, the sum of both may have been paid.
        case extra
        /// A balance, a subtotal, cash handed over, words in the message…: never what was paid.
        case other

        var isPaid: Bool { if case .paid = self { true } else { false } }
    }

    /// First match wins, so "Tổng phí" is a fee and "Tổng thanh toán" is the total.
    private static let roles: [(String, Role)] = [
        (#"so du|\bsd\b|balance|han muc|\blimit|kha dung|available|\bdiem\b|points|xu\b|noi dung|loi nhan|ghi chu|dien giai"#
            + #"|tong dai|hotline|\bcskh\b|toi thieu|minimum|\bmin\b"#, .other),
        (#"(?:phai|can) (?:thanh toan|tra)|tong (?:so )?(?:tien )?(?:thanh toan|phai tra)|amount (?:paid|due)|(?:you|total) paid|grand total"#
            + #"|(?:tong|so|thanh) (?:cong |tien )?sau (?:khi )?(?:giam|khuyen mai|chiet khau|thue)|^\W*thanh toan\W*$"#, .paid(rank: 0)),
        (#"giam gia|\bgiam\b|khuyen mai|chiet khau|discount|voucher|coupon|tiet kiem|\bsav(?:ed|ings?)\b|hoan tien|cashback"#, .discount),
        (#"khach (?:hang )?(?:dua|tra|thanh toan)|tien (?:mat|thoi|thua|coc)|thoi lai|tra lai|\bcash\b|\bchange\b|tendered|dat coc|deposit"#
            + #"|con (?:lai|no)\b|remaining|outstanding"#, .other),
        (#"tam tinh|sub ?-?total|tien hang|don gia|unit price|gia goc|gia niem yet"#, .other),
        (#"\bvat\b|\bthue\b|\btax\b|\bgst\b|\btip\b|(?<!chi )\bphi\b|\bfees?\b|surcharge|phu thu"#, .extra),
        (#"tong (?:chi|thu)\b(?! phi)|(?:tien|tong) (?:vao|ra)\b|chi tieu (?:thang|tuan)|total (?:spent|spending|income)|money (?:in|out)"#, .other),
        (#"t(?:ong|\.) ?(?:cong|tien|so tien)\b|\btong\b|\btotal\b"#, .paid(rank: 1)),
        (#"so tien|thanh tien|\bamount\b|gia tri (?:giao dich|gd)"#, .paid(rank: 2)),
    ]

    static func role(of label: String) -> Role? {
        // "(đã gồm VAT)" and "đã bao gồm phí" say nothing about which number this is.
        let plain = label.replacingOccurrences(
            of: #"\([^)]*\)?|\b(?:da |chua )?(?:bao )?gom .*|\bincl(?:uding|\.|udes)? .*"#, with: " ", options: .regularExpression)
        return roles.first { plain.range(of: $0.0, options: .regularExpression) != nil }?.1
    }

    static let done = #"(?<!khong )(?<!chua )(?<!chua duoc )(?<!not )(?<!be )\b(?:thanh cong|successful(?:ly)?|success|completed?"#
        + #"|hoan (?:tat|thanh)|da (?:thanh toan|chuyen|nhan(?! don))|paid|approved)\b"#
    static let failed = #"\b(?:(?:khong|chua)(?: duoc)? (?:thanh cong|hoan (?:tat|thanh)|thanh toan)|that bai|(?:bi )?tu choi|da huy"#
        + #"|dang (?:duoc )?(?:xu ly|thuc hien|cho)|cho (?:xu ly|duyet|xac nhan|thanh toan)"#
        // A bill or a card statement, still to be paid.
        + #"|den han|qua han|han (?:thanh toan|tra)|(?:thanh toan|tra) toi thieu|due (?:date|by)|minimum payment|overdue"#
        + #"|unpaid|incomplete|to be paid|not (?:completed?|successful|paid|approved)|failed|declined|unsuccessful|cancell?ed|pending|processing|rejected)\b"#
    /// Buttons of a screen where nothing has been paid yet.
    static let notYet = #"^\W*(?:dat hang|dat don|mua (?:ngay|hang)|thanh toan ngay|(?:nhap|xac thuc) (?:otp|ma pin)|xac nhan(?: giao dich| chuyen tien| thanh toan| va .*)?"#
        + #"|tiep tuc|chuyen tien ngay|place order|pay now|confirm(?: payment| transfer)?|continue|check ?out)(?:\W.{0,16})?$"#
    /// A second way of saying what was paid, after the total: "Đã thanh toán 3.000.000", "Visa charged $58.00".
    static let settled = #"\b(?:da (?:thanh toan|tra)|paid|charged|visa|mastercard|napas|the|qr|chuyen khoan)\b"#
    static let transfer = #"\b(?:chuyen (?:tien|khoan)|giao dich|nguoi (?:nhan|thu huong|chuyen)|tai khoan|transfer(?:red)?|transaction|recipient)\b"#
    static let received = #"\b(?:(?<!nguoi )(?<!khoan )(?<!tk )(?<!don vi )nhan (?:duoc |chuyen )?(?:tien|khoan)|da nhan|tien vao|cong tien|ghi co|hoan tien|refund(?:ed)?|received|credited)\b"#
    static let spent = #"\b(?:chuyen (?:tien|khoan)|thanh toan|da (?:chuyen|tra)|ghi no|mua|sent|paid|payment|purchase)\b"#
    /// Money that stays the user's own, or purchases that were counted already. A phone top-up is a purchase.
    static let ownMoney = #"\b(?:nap tien(?! (?:dien thoai|dt|cho))|nap (?:vao )?vi|rut (?:tien|ve|tu)|cash withdrawal|atm"#
        + #"|(?:mo|gui|tat toan) (?:so |tai khoan |tien )?tiet kiem|savings (?:account|deposit)"#
        + #"|(?:thanh toan|tra) (?:no |du no |sao ke )?the (?:tin dung|td)|tra no the"#
        + #"|(?:thanh toan|tra) (?:du no|sao ke)|wallet top[- ]?up|credit card (?:re)?payment|between (?:my|your|own) accounts)\b"#

    // MARK: Labels with a value beside or below them

    static let payee = #"(?:ten )?(?:nguoi|don vi) (?:nhan|thu huong|chap nhan(?: the| thanh toan)?)|ten (?:tai khoan )?(?:nhan|thu huong|nguoi nhan)"#
        + #"|chu tai khoan|nha cung cap|(?:ten )?cua hang|dich vu|merchant|recipient(?: name)?|beneficiary(?: name)?|payee|paid to|to"#
    static let payer = #"(?:ten )?nguoi (?:chuyen|gui)|(?:ten )?tai khoan (?:chuyen|gui)|sender|from"#
    static let note = #"(?:noi dung|loi nhan|loi nhan gui|ghi chu|dien giai|message|note|description|remarks?|reference note)"#
        + #"(?: (?:chuyen (?:khoan|tien)|giao dich|thanh toan))?"#
    static let ownAccount = #"tu (?:tai khoan|tk|the)|(?:tai khoan|tk|the) (?:nguon|trich no|thanh toan)|nguon tien|from (?:account|card)|paid with"#

    /// Rows at the top of a receipt that are not the shop's name.
    static let notShop = #"hoa don|phieu|bien lai|\bbill\b|receipt|invoice|dia chi|address|\b(?:dt|tel|sdt|mst|so|ban|ngay|thu ngan|quay|gio)\b"#
        + #"|\b(?:gst|eftpos|chua|den han|don hang|gio hang|mua hang)\b|cam on|welcome|kinh chao|thank|www|http|\.vn|\.com"#
}
