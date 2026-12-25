import Core

/// Which entries "hôm qua" belongs to. See `SpokenTextParser`; mirrored in backend/internal/parse/spoken.go.
extension SpokenTextParser {
    /// A day said next to a word. `leads` when it came first in its clause.
    struct Day: Equatable {
        var ago: Int
        var leads: Bool
    }

    struct Clause {
        var entries: [(String, Money)]
        var day: Day?
    }

    private static let days = ["nay": 0, "qua": 1, "kia": 2]
    private static let partsOfDay: Set<String> = ["hôm", "sáng", "trưa", "chiều", "tối", "đêm"]

    /// Takes "hôm qua" or "tối nay" out of the text and leaves it on the word beside it.
    static func takeDays(from tokens: [Token]) -> [Token]? {
        var t = tokens, i = 0
        while i + 1 < t.count {
            guard let ago = days[t[i + 1].key], partsOfDay.contains(t[i].key), !t[i].endsClause else {
                i += 1
                continue
            }
            var leads = i == 0 || t[i - 1].endsClause, beside = i
            let ends = t[i + 1].endsClause
            t.removeSubrange(i...(i + 1))
            if i > 0, i == t.count || (ends && !leads) {
                (beside, leads) = (i - 1, false)
                t[beside].endsClause = true
            }
            if beside == t.count { return nil }
            if let other = t[beside].day, other.ago != ago { return nil }
            t[beside].day = Day(ago: ago, leads: leads)
        }
        return t
    }

    /// "Hôm qua ăn trưa 45 nghìn, grab 32 nghìn" is all yesterday; "bún 50 nghìn, hôm qua đổ xăng 100 nghìn" is
    /// today and yesterday. Nil when an entry could be on either day.
    static func shareDays(_ clauses: [Clause]) -> [Int]? {
        let said = clauses.indices.filter { clauses[$0].day != nil }
        if clauses.isEmpty || clauses.contains(where: { $0.entries.count > 1 && $0.day?.leads == false }) { return nil }
        guard let first = said.first, let firstDay = clauses[first].day else { return clauses.map { _ in 0 } }
        var result: [Int] = []
        for (i, clause) in clauses.enumerated() {
            if let day = clause.day {
                result.append(day.ago)
            } else if firstDay.leads, i < first {
                result.append(0)
            } else if firstDay.leads, first == 0, said.count == 1 {
                result.append(firstDay.ago)
            } else {
                return nil
            }
        }
        return result
    }

    /// Money coming in, and "I said that wrong".
    static func isNotSpending(_ tokens: [Token]) -> Bool {
        let pairs: [String: Set<String>] = [
            "nhận": ["lương", "thưởng", "tiền"], "lãnh": ["lương", "thưởng"], "lĩnh": ["lương", "thưởng"],
            "được": ["thưởng", "hoàn"], "hoàn": ["tiền"], "không": ["phải"],
        ]
        return tokens.contains { ["nhầm", "refund", "salary"].contains($0.key) }
            || zip(tokens, tokens.dropFirst()).contains { pairs[$0.key]?.contains($1.key) ?? false }
    }
}
