import Foundation
import Persistence

/// Decides whether a new report is a purchase the app already has, such as one card payment that
/// both Apple Pay and the bank report.
///
/// Only reports from different places are ever joined: two equal purchases from the same bank are two
/// purchases. When the evidence is mixed the two stay apart with a "possible duplicate" mark.
enum DuplicateRule {
    static let window: TimeInterval = 10 * 60

    enum Verdict: Equatable {
        case separate
        case merge(into: UUID)
        case possible(of: UUID)
    }

    /// `known`: rows with the same kind, amount and currency that happened or arrived inside `window`,
    /// each with the rows already merged into it.
    static func verdict(for new: TransactionRecord, known: [[TransactionRecord]]) -> Verdict {
        var possible: UUID?
        let nearestFirst = known.filter { !$0.isEmpty }.sorted {
            abs($0[0].occurredAt.timeIntervalSince(new.occurredAt)) < abs($1[0].occurredAt.timeIntervalSince(new.occurredAt))
        }
        for group in nearestFirst {
            // This bank or Apple Pay has already reported that purchase, so this is another one.
            if group.contains(where: { channel($0) == channel(new) }) {
                // Unless nobody knows which app sent them: then only the user can tell.
                if channel(new) == "app:" { possible = possible ?? group[0].id }
                continue
            }
            let isSame = group.allSatisfy { isSamePurchase($0, new) }
            // Only the arrival times are close: the bank's clock may be in another zone, or it is another purchase.
            guard abs(group[0].occurredAt.timeIntervalSince(new.occurredAt)) <= window else {
                if isSame { possible = possible ?? group[0].id }
                continue
            }
            if isSame { return .merge(into: group[0].id) }
            possible = possible ?? group[0].id
        }
        return possible.map { .possible(of: $0) } ?? .separate
    }

    private static func isSamePurchase(_ a: TransactionRecord, _ b: TransactionRecord) -> Bool {
        // The user typed one of them: they decide.
        guard isAutomatic(a), isAutomatic(b) else { return false }
        // Two banks do not report the same card payment.
        if isBank(a), isBank(b) { return false }
        // May be a card and the account behind it, or two different cards.
        if let x = a.cardLast4, let y = b.cardLast4, x != y { return false }
        if let x = a.merchant, let y = b.merchant, !looksAlike(x, y) { return false }
        return true
    }

    static func channel(_ t: TransactionRecord) -> String {
        t.source == .notification ? "app:" + fold(t.sourceApp ?? "") : t.source.rawValue
    }

    private static func isAutomatic(_ t: TransactionRecord) -> Bool {
        t.source == .notification || t.source == .applepay
    }

    static func isBank(_ t: TransactionRecord) -> Bool {
        guard t.source == .notification, let app = t.sourceApp else { return false }
        let name = fold(app)
        return name.contains("bank") || !words(name).isDisjoint(with: bankWords)
    }

    /// Banks whose app name does not contain "bank".
    private static let bankWords: Set<String> = [
        "vcb", "digibank", "techcom", "hsbc", "chartered", "sc", "bidv", "smartbanking", "ipay", "acb", "mb", "vib", "myvib",
        "ocb", "msb", "shb", "hdb", "scb", "seab", "uob", "shinhan", "woori", "citi", "timo", "cake", "tnex", "anz", "asb", "bnz",
    ]

    /// Banks shorten and decorate shop names ("PHO SO 8 HCM VNM"), so one shared word is enough.
    static func looksAlike(_ a: String, _ b: String) -> Bool {
        let x = words(fold(a)), y = words(fold(b))
        if !x.filter({ $0.count >= 3 }).isDisjoint(with: y) { return true }
        let joinedX = fold(a).filter(\.isLetter), joinedY = fold(b).filter(\.isLetter)
        guard min(joinedX.count, joinedY.count) >= 3 else { return joinedX == joinedY }
        if joinedX.contains(joinedY) || joinedY.contains(joinedX) { return true }
        // Without the processor's name, "PAYOO*TIEMHOAMA" is the start of "Tiệm Hoa Mai", cut short by the bank.
        let shopX = afterProcessor(a), shopY = afterProcessor(b)
        return min(shopX.count, shopY.count) >= 5 && (shopX.hasPrefix(shopY) || shopY.hasPrefix(shopX))
    }

    /// The letters of the shop in "PAYOO*TIEMHOAMAI_0418"; all letters when no processor is named.
    private static func afterProcessor(_ name: String) -> String {
        fold(String(name.split(separator: "*").last ?? "")).filter(\.isLetter)
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    static func fold(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "đ", with: "d")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }
}
