import Foundation

/// Finds who sent a notification when the shortcut did not pass the app's name.
enum BankName {
    private static let known: [(name: String, words: String)] = [
        ("HSBC", "hsbc"), ("Techcombank", "techcombank|tcb"), ("Timo", "timo"), ("Standard Chartered", "standard chartered"),
        ("Vietcombank", "vietcombank|vcb"), ("BIDV", "bidv"), ("VietinBank", "vietinbank"), ("Agribank", "agribank"),
        ("ACB", "acb"), ("MB Bank", "mb ?bank"), ("VPBank", "vpbank"), ("TPBank", "tpbank"), ("Sacombank", "sacombank"),
        ("VIB", "vib"), ("OCB", "ocb"), ("MSB", "msb"), ("SHB", "shb"), ("HDBank", "hdbank"), ("UOB", "uob"),
        ("Shinhan", "shinhan"), ("Grab", "grab"), ("MoMo", "momo"), ("ZaloPay", "zalopay"), ("ShopeePay", "shopeepay"),
    ]

    /// Only the first line, where the title is: further down a name may be the bank the money went to.
    /// Nil when it names nobody or more than one.
    static func first(in text: String) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline).first else { return nil }
        let title = NotificationText(String(line))
        let found = known.filter { title.has(#"\b(?:\#($0.words))\b"#) }
        return found.count == 1 ? found[0].name : nil
    }
}
