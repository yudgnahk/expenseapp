/// The words banks use, as patterns for `NotificationText.folded` (lower case, no Vietnamese marks).
/// To teach the rules a new bank, add its wording here and a case to `NotificationCases.swift`.
enum Vocabulary {
    // MARK: Card statements

    static let statement = #"\b(?:sao ke|statement)\b"#
    static let balanceLabel = #"\b(?:(?:statement|outstanding|closing) balance|total (?:amount )?due|(?<!min )(?<!minimum )amount due"#
        + #"|(?:tong )?(?:so )?du no(?: sao ke| cuoi ky| ky nay)?|so du sao ke|(?:tong )?so tien (?:can |phai )?thanh toan)\b(?! toi thieu)"#
    static let minimumLabel = #"\b(?:min(?:imum)?\.?(?: (?:payment|amount|due|amt|repayment))*"#
        + #"|(?:so tien |du no )?(?:thanh toan |tra )?toi thieu)\b"#
    static let dueLabel = #"\b(?:(?:payment )?due (?:date|by|on)|pay(?:ment)? by|(?:ngay |han )?den han(?: thanh toan)?"#
        + #"|han (?:cuoi )?(?:thanh toan|tra(?: no)?)|(?:thanh toan )?truoc(?: ngay)?|han(?=[ :]{1,2}[0-9]))\b"#
    static let statementDateLabel = #"\b(?:statement date|ngay (?:chot |lap )?sao ke|sao ke ngay)\b"#

    // MARK: Money in and out

    /// Words that say money has left or arrived.
    static let spent = #"\b(?:chi tieu|(?:da|bi|vua) tru|tru (?:tien|phi)|rut tien|ghi no"#
        + #"|(?:ban|quy khach) (?:da |vua )?chuyen|(?:thanh toan|giao dich|chuyen (?:khoan|tien)) thanh cong"#
        + #"|(?:da|vua) thanh toan|thanh toan (?:[^.\n]|\.(?=[0-9])){1,40} thanh cong"#
        + #"|spent|purchased?|paid|charged|debited|withdraw(?:al|n)?|you (?:have |just )?(?:sent|transferred)"#
        + #"|payment (?:was |is )?(?:successful|completed?))\b"#
    static let received = #"\b(?:ghi co|(?<!nguoi )nhan (?:duoc|tien|chuyen khoan)|(?:da|vua) nhan|cong tien|(?:da )?(?:duoc )?hoan tien"#
        + #"|tien vao|da vao (?:tk|tai khoan)|refund(?:ed)?|credited|received|cashback)\b"#
    /// Words for a payment that do not say which way the money went, or that it moved at all.
    static let generic = #"\b(?:thanh toan|giao dich|gd|mua|chuyen (?:khoan|tien)|tru|payment|transaction|transfer(?:red)?)\b"#
    static let toUser = #"\b(?:cho ban|to you|(?:den|vao) (?:tk|tai khoan)(?: cua)?(?: ban| quy khach)?)\b"#
    static let user = #"\b(?:ban|quy khach|you|your)\b"#
    /// It has happened, so an ad or a notice around it must not hide it.
    static let completed = #"\b(?:thanh cong|(?:da|vua) (?:thanh toan|tru|chi|nhan|chuyen|hoan)|you (?:have |just )?(?:spent|paid|received|sent)|successful(?:ly)?)\b"#
    static let creditCard = #"\b(?:the (?:tin dung|td)|credit card|du no)\b"#
    static let cardPayment = #"\b(?:(?:thanh toan|tra)(?: no)?(?: du no| sao ke)?(?: cho)? (?:the|du no|sao ke)"#
        + #"|thanh toan [0-9][0-9.,]*\s?(?:vnd|dong|d|₫)? cho the (?:tin dung|td)"#
        + #"|(?:da )?nhan (?:duoc )?(?:khoan |tien )?thanh toan|payment (?:was |has been )?(?:received|credited|posted)"#
        + #"|received (?:your |a )?payment|(?:card )?repayment|card payment (?:was |has been )?received|thank you for your payment)\b"#
    static let failed = #"\b(?:khong thanh cong|that bai|(?:bi )?tu choi|khong du so du|declined|failed|unsuccessful|rejected)\b"#
    /// What stands right before a balance or a limit. Matched against the end of the text before the amount.
    static let sideFigureBefore = #"\b(?:so du|sd|sdc|sdkd|balance|bal|avail(?:able)?|han muc|limit)\b"#
        + #"(?![^0-9\n]{0,40}\b(?:thay doi|bien dong|tang|giam|gd|chi tieu|tru)\b)[^0-9\n.;|]{0,40}$"#
    /// A fee next to a purchase is not the purchase; a fee alone is what was charged.
    static let feeBefore = #"\b(?:phi|fee)\b[^0-9\n.;|]{0,24}$"#
    static let balanceWord = #"\b(?:so du|sd|sdc|sdkd|balance)\b"#

    // MARK: Not worth logging

    /// Words that come with a one-time code. `RuleReader.holdsOneTimeCode` then looks for the code itself.
    static let oneTimeCode = #"\b(?:s?otp|ma (?:xac (?:thuc|nhan|minh)|kich hoat|bao mat|dang nhap|pin)|passcode|(?:your|this|the) code"#
        + #"|(?:verification|security|activation|log[ -]?in|sign[ -]?in|access|one[- ]time) (?:code|password|pin|passcode))\b"#
    /// "Never share your OTP": many real transactions end with it. Kept when it holds a number, which may be the code.
    static let otpWarning = #"\b(?:khong|tuyet doi|dung|never|do not|don'?t)\b[^.\n0-9]{0,60}"#
        + #"\b(?:otp|ma xac (?:thuc|nhan|minh)|ma nay|code|password|mat khau|pin)\b[^.\n0-9]*(?=[.\n]|$|\b(?:hotline|lien he|goi|call)\b)"#
    /// How a payment was approved, not a code.
    static let otpMethod = #"\b(?:bang|qua|with|by|via|using) (?:smart |soft |sms )?otp\b|\bsmart otp\b"#
    static let code = #"(?<![0-9a-z.,/:*])(?:[0-9]{4,8}|[0-9]{3}[ -][0-9]{3,4})(?![0-9a-z]|[.,/:][0-9])"#
    /// Phone numbers and references, which look like codes.
    static let otherNumber = #"\b(?:hotline|lien he|goi|call|tel|phone|sdt|ref|trace|(?:ma|so) (?:gd|giao dich|tham chieu))\b[^0-9\n]{0,14}[0-9][0-9 .]{2,14}"#
    static let promotion = #"\b(?:uu dai|khuyen mai|voucher|ma giam|giam (?:gia|ngay|den|toi|[0-9])|hoan (?:tien )?(?:ngay |len )?(?:den|toi|[0-9]+ ?%)"#
        + #"|mien phi|vay (?:nhanh|tieu|von|online|ngay)|qua tang|tang (?:ngay|ban)|co hoi|trung thuong|quay so|mo the|dang ky ngay|promo(?:tion)?|offers?|deals?|up to"#
        + #"|apply now|sale|exclusive|rewards?)\b|[0-9] ?% off"#
    static let notice = #"\b(?:bao tri|nang cap he thong|maintenance|dang nhap|log(?:ged)?[ -]?in|sign(?:ed)?[ -]?in|thiet bi moi|new device"#
        + #"|cap nhat (?:ung dung|phien ban|thong tin|sinh trac)|lich nghi|bieu phi|lai suat|mat khau|password|dieu khoan|terms)\b"#

    /// Someone asks to be paid; nothing has moved yet.
    static let request = #"\b(?:can thanh toan|vui long (?:thanh toan|tra|nap)|sap den han|yeu cau (?:thanh toan|chuyen tien)|nhac (?:thanh toan|no)"#
        + #"|please (?:pay|settle)|payment (?:reminder|request)|(?:is|are) due|requests? )\b"#
    static let account = #"\b(?:tk|tai khoan|account|acct)\b[^\n]{0,12}[0-9x*]"#
    static let accountNumber = #"\b(?:tk|stk|tai khoan|account|acct|a/c)\b[ :.]{0,3}[0-9x*]{4,}"#

    static let plainVietnamese = #"\b(?:luc|tai|so du|sd|gd|giao dich|cua|ngay|da|thanh toan)\b"#
    static let merchant = #"\b(?:tai|at)\s+(?!khoan\b|[0-9])(.{2,60}?)(?=\s+(?:vao|luc|ngay|on|bang|qua|with|using|so tien|for|via)\b|\s*[.…;,(\n]|\s+[0-9]{1,2}[:/\-]|\s+[+\-−][0-9]|$)"#
    static let note = #"\b(?:nd|noi dung|content|description|desc)\s?:\s*(.{2,80}?)(?=[.;\n]|$)"#
    static let time = #"(?<![0-9:])([01]?[0-9]|2[0-3]):([0-5][0-9])(?::[0-5][0-9])?(?:\s?(am|pm|sa|ch)\b)?(?![0-9])"#
}
