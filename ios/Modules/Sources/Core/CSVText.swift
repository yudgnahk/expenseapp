import Foundation

/// Reads and writes CSV text (RFC 4180), with the separators Excel uses around the world.
public enum CSVText {
    public enum Separator: Character, CaseIterable, Sendable {
        case comma = ",", semicolon = ";", tab = "\t"
    }

    public struct Row: Equatable, Sendable {
        /// Where the row starts in the file, from 1.
        public let line: Int
        public let cells: [String]
    }

    public enum Failure: Error, Equatable {
        /// Usually saved by Excel in an old Windows encoding, which has already lost the Vietnamese letters.
        case notUTF8
        /// A quote opened on this line never closes.
        case openQuote(line: Int)
    }

    // MARK: - Writing

    /// UTF-8 with the byte order mark Excel needs to read Vietnamese.
    public static func encode(_ rows: [[String]], separator: Separator) -> Data {
        var text = "\u{FEFF}"
        for row in rows {
            text += row.map { quoted($0, separator) }.joined(separator: String(separator.rawValue))
            text += "\r\n"
        }
        return Data(text.utf8)
    }

    private static func quoted(_ cell: String, _ separator: Separator) -> String {
        let needsQuotes = cell.first == " " || cell.last == " " || cell.unicodeScalars.contains {
            $0 == "\"" || $0 == "\r" || $0 == "\n" || Character($0) == separator.rawValue
        }
        return needsQuotes ? "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : cell
    }

    // MARK: - Reading

    /// UTF-8, or the UTF-16 that Excel calls "Unicode Text".
    public static func text(from data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard let text = String(data: data, encoding: .utf16) else { throw Failure.notUTF8 }
            return text
        }
        guard let text = String(data: data, encoding: .utf8) else { throw Failure.notUTF8 }
        return text
    }

    /// Finds the separator from the first line. Blank rows are left out.
    public static func decode(_ text: String) throws -> [Row] {
        // Scalars, because Swift treats CR LF as one character.
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        var start = 0
        var line = 1
        var separator = mostUsed(in: scalars)
        // Excel's own hint, "sep=;", on a line before the header.
        if scalars.count > 4, String(String.UnicodeScalarView(scalars[0..<4])).lowercased() == "sep=",
           let hint = Separator(rawValue: Character(scalars[4])) {
            separator = hint
            start = scalars.firstIndex(of: "\n").map { $0 + 1 } ?? scalars.count
            line = 2
        }
        return try rows(scalars[start...], separator, line)
    }

    private static func mostUsed(in scalars: [Unicode.Scalar]) -> Separator {
        var counts: [Separator: Int] = [:]
        var isQuoted = false
        for c in scalars {
            if c == "\"" { isQuoted.toggle() }
            if isQuoted { continue }
            if c == "\n" || c == "\r" { break }
            if let separator = Separator(rawValue: Character(c)) { counts[separator, default: 0] += 1 }
        }
        return Separator.allCases.max { counts[$0, default: 0] < counts[$1, default: 0] } ?? .comma
    }

    private static func rows(_ scalars: ArraySlice<Unicode.Scalar>, _ separator: Separator, _ firstLine: Int) throws -> [Row] {
        var rows: [Row] = []
        var cells: [String] = []
        var cell = String.UnicodeScalarView()
        var line = firstLine, rowLine = firstLine, quoteLine = firstLine
        var isQuoted = false
        var i = scalars.startIndex

        func endRow() {
            cells.append(String(cell))
            cell.removeAll()
            if cells.contains(where: { !$0.isEmpty }) { rows.append(Row(line: rowLine, cells: cells)) }
            cells.removeAll()
        }

        while i < scalars.endIndex {
            let c = scalars[i]
            let next = i + 1 < scalars.endIndex ? scalars[i + 1] : nil
            if c == "\n" || (c == "\r" && next != "\n") { line += 1 }
            if isQuoted {
                if c != "\"" {
                    cell.append(c)
                } else if next == "\"" {
                    cell.append(c)
                    i += 1
                } else {
                    isQuoted = false
                }
            } else if c == "\"", cell.isEmpty {
                isQuoted = true
                quoteLine = line
            } else if Character(c) == separator.rawValue {
                cells.append(String(cell))
                cell.removeAll()
            } else if c == "\r" || c == "\n" {
                if c == "\r", next == "\n" {
                    i += 1
                    line += 1
                }
                endRow()
                rowLine = line
            } else {
                cell.append(c)
            }
            i += 1
        }
        if isQuoted { throw Failure.openQuote(line: quoteLine) }
        endRow()
        return rows
    }
}
