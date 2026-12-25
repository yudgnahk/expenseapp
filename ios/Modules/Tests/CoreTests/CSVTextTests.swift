import Foundation
import Testing
@testable import Core

@Suite struct CSVTextTests {
    @Test(arguments: CSVText.Separator.allCases)
    func awkwardTextComesBackExactly(separator: CSVText.Separator) throws {
        let rows = [["a", "b"], ["phở, bún; chả\tcá", "nói \"ngon\""], ["hai\r\ndòng\nba", " có cách "],
                    ["", "x"], ["đ", "👩‍👧"]]
        let data = CSVText.encode(rows, separator: separator)
        #expect(data.starts(with: [0xEF, 0xBB, 0xBF]))
        #expect(try CSVText.decode(CSVText.text(from: data)).map(\.cells) == rows)
    }

    @Test func readsWhatExcelSaves() throws {
        // "Unicode Text": UTF-16, tabs.
        let utf16 = Data([0xFF, 0xFE]) + "id\tnote\r\n1\tcà phê\r\n".data(using: .utf16LittleEndian)!
        #expect(try CSVText.decode(CSVText.text(from: utf16)).map(\.cells) == [["id", "note"], ["1", "cà phê"]])
        // The separator hint, old line ends, no line end at the end, and the empty rows Excel leaves behind.
        #expect(try CSVText.decode("sep=;\r\na;b\r\n1;2,5").map(\.cells) == [["a", "b"], ["1", "2,5"]])
        #expect(try CSVText.decode("a,b\r1,2\r").map(\.cells) == [["a", "b"], ["1", "2"]])
        #expect(try CSVText.decode("a;b\n;\n\n1;2\n").map(\.cells) == [["a", "b"], ["1", "2"]])
    }

    @Test func saysWhichLineIsWrong() throws {
        let rows = try CSVText.decode("a,b\r\n\"x\r\ny\",1\r\n\r\nz,2\r\n")
        #expect(rows.map(\.line) == [1, 2, 5])
        #expect(throws: CSVText.Failure.openQuote(line: 2)) { try CSVText.decode("a,b\n\"x,1\ny,2\n") }
        // Windows-1258, how old Excel saves Vietnamese.
        #expect(throws: CSVText.Failure.notUTF8) { try CSVText.text(from: Data([0x63, 0xE0, 0x20, 0x70, 0x68, 0xEA])) }
    }

    @Test func anEmptyFileHasNoRows() throws {
        #expect(try CSVText.decode("").isEmpty)
        #expect(try CSVText.decode("\u{FEFF}\r\n").isEmpty)
    }
}
