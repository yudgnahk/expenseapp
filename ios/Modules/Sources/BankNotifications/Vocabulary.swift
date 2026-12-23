/// The words banks use, as patterns for `NotificationText.folded` (lower case, no Vietnamese marks).
/// To teach the rules a new bank, add its wording here and a case to `NotificationCases.swift`.
enum Vocabulary {
    // MARK: Card statements

    static let statement = #"\b(?:sao ke|statement)\b"#
    static let balanceLabel = #"\b(?:(?:statement|outstanding|closing) balance|total (?:amount )?due|amount due"#
        + #"|(?:tong )?(?:so )?du no(?: sao ke| cuoi ky| ky nay)?|so du sao ke|(?:tong )?so tien (?:can |phai )?thanh toan)\b(?! toi thieu)"#
    static let minimumLabel = #"\b(?:min(?:imum)?\.?(?: (?:payment|amount|due|amt|repayment))*"#
        + #"|(?:so tien |du no )?(?:thanh toan |tra )?toi thieu)\b"#
    static let dueLabel = #"\b(?:(?:payment )?due (?:date|by|on)|pay(?:ment)? by|(?:ngay |han )?den han(?: thanh toan)?"#
        + #"|han (?:cuoi )?(?:thanh toan|tra(?: no)?)|(?:thanh toan )?truoc(?: ngay)?)\b"#
    static let statementDateLabel = #"\b(?:statement date|ngay (?:chot |lap )?sao ke|sao ke ngay)\b"#

    // MARK: Money in and out

    static let spent = #"\b(?:chi tieu|(?:da |bi )?tru(?: tien)?|thanh toan|giao dich|gd|mua|rut tien|chuyen (?:khoan|tien)|ghi no"#
        + #"|spent|purchased?|paid|payment|charged|debited|withdraw(?:al|n)?|transaction|transferred)\b"#
    static let received = #"\b(?:ghi co|(?<!nguoi )nhan (?:duoc|tien)|da nhan|cong tien|(?:da )?(?:duoc )?hoan tien|tien vao"#
        + #"|refund(?:ed)?|credited|received|cashback)\b"#
    static let creditCard = #"\b(?:the (?:tin dung|td)|credit card|du no)\b"#
    static let cardPayment = #"\b(?:(?:thanh toan|tra)(?: no)?(?: du no| sao ke)?(?: cho)? (?:the|du no|sao ke)"#
        + #"|(?:da )?nhan (?:duoc )?(?:khoan |tien )?thanh toan|payment (?:was |has been )?(?:received|credited|posted)"#
        + #"|received (?:your |a )?payment|(?:card )?repayment|card payment|thank you for your payment)\b"#
    static let failed = #"\b(?:khong thanh cong|that bai|(?:bi )?tu choi|khong du so du|declined|failed|unsuccessful|rejected)\b"#
    /// What stands right before a balance, a limit or a fee. Matched against the end of the text before the amount.
    static let sideFigureBefore = #"\b(?:so du|sd|sdc|sdkd|balance|bal|avail(?:able)?|han muc|limit|phi|fee)(?! (?:thay doi|bien dong|tang|giam))[^0-9\n]{0,18}$"#

    // MARK: Not worth logging

    /// Matched after `otpWarning` is removed: many real transactions end with "never share your OTP".
    static let oneTimeCode = #"\b(?:s?otp|ma (?:xac (?:thuc|nhan|minh)|kich hoat)|(?:verification|security|activation|one[- ]time) (?:code|password|pin|passcode)|passcode)\b"#
        + #"[^0-9]{0,60}\b[0-9]{3}[ -]?[0-9]{1,5}\b"#
        + #"|\b[0-9]{3}[ -]?[0-9]{1,5}\b (?:is|la) [^.\n]{0,50}\b(?:otp|code|password|passcode|pin|ma)\b"#
    static let otpWarning = #"\b(?:khong|tuyet doi|dung|never|do not|don'?t)\b[^.\n]{0,60}\b(?:otp|ma xac (?:thuc|nhan|minh)|code|password|mat khau|pin)\b[^.\n]*"#
    static let promotion = #"\b(?:uu dai|khuyen mai|voucher|ma giam|giam (?:gia|ngay|den|toi|[0-9])|hoan (?:tien )?(?:ngay |len )?(?:den|toi|[0-9]+ ?%)"#
        + #"|mien phi|qua tang|tang (?:ngay|ban)|co hoi|trung thuong|quay so|mo the|dang ky ngay|promo(?:tion)?|offers?|deals?|up to"#
        + #"|apply now|sale|exclusive|rewards?)\b|[0-9] ?% off"#
    static let notice = #"\b(?:bao tri|nang cap he thong|maintenance|dang nhap|log(?:ged)?[ -]?in|sign(?:ed)?[ -]?in|thiet bi moi|new device"#
        + #"|cap nhat (?:ung dung|phien ban|thong tin|sinh trac)|lich nghi|bieu phi|lai suat|mat khau|password|dieu khoan|terms)\b"#

    /// Someone asks to be paid; nothing has moved yet.
    static let request = #"\b(?:vui long (?:thanh toan|tra|nap)|sap den han|yeu cau (?:thanh toan|chuyen tien)|nhac (?:thanh toan|no)"#
        + #"|please (?:pay|settle)|payment (?:reminder|request)|(?:is|are) due|requests? )\b"#
    static let account = #"\b(?:tk|tai khoan|account|acct)\b[^\n]{0,12}[0-9x*]"#

    static let plainVietnamese = #"\b(?:luc|tai|so du|sd|gd|giao dich|cua|ngay|da|thanh toan)\b"#
    static let merchant = #"\b(?:tai|at)\s+(?![0-9])(.{2,60}?)(?=\s+(?:vao|luc|ngay|on|bang|qua|with|using|so tien|for|via)\b|\s*[.;,(\n]|\s+[0-9]{1,2}[:/\-]|$)"#
    static let note = #"\b(?:nd|noi dung|content|description|desc)\s?:\s*(.{2,80}?)(?=[.;\n]|$)"#
    static let time = #"(?<![0-9:])([01]?[0-9]|2[0-3]):([0-5][0-9])(?::[0-5][0-9])?(?![0-9])"#
}
