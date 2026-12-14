import Core
import Foundation
import Testing
@testable import OnDeviceParser

/// Runs the shared fixtures in eval/fixtures/ that the Go parser is also tested against.
enum Fixtures {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // OnDeviceParserTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // Modules
        .deletingLastPathComponent() // ios
        .deletingLastPathComponent() // repo root
        .appending(path: "eval/fixtures")

    static func load<T: Decodable>(_ name: String, as: T.Type) throws -> T {
        let data = try Data(contentsOf: directory.appending(path: name))
        return try JSONDecoder().decode(T.self, from: data)
    }
}

struct AmountCase: Decodable, CustomTestStringConvertible, Sendable {
    let input: String
    let ok: Bool
    let currency: String?
    let minor: Int64?
    var testDescription: String { input }
}

struct QuickTextCase: Decodable, CustomTestStringConvertible, Sendable {
    struct Item: Decodable, Sendable {
        let description: String
        let currency: String
        let minor: Int64
    }
    let input: String
    let ok: Bool
    let items: [Item]?
    var testDescription: String { input }
}

@Suite struct AmountFixtureTests {
    static let cases = (try? Fixtures.load("amounts.json", as: [AmountCase].self)) ?? []

    @Test func fixturesLoaded() {
        #expect(!Self.cases.isEmpty, "eval/fixtures/amounts.json not found at \(Fixtures.directory.path)")
    }

    @Test(arguments: cases)
    func parsesAmount(_ c: AmountCase) {
        let got = AmountParser.parse(c.input, defaultCurrency: .vnd)
        if c.ok {
            #expect(got?.minor == c.minor)
            #expect(got?.currency.code == c.currency)
        } else {
            #expect(got == nil)
        }
    }
}

@Suite struct QuickTextFixtureTests {
    static let cases = (try? Fixtures.load("quick_text.json", as: [QuickTextCase].self)) ?? []

    @Test func fixturesLoaded() {
        #expect(!Self.cases.isEmpty)
    }

    @Test(arguments: cases)
    func parsesQuickText(_ c: QuickTextCase) {
        let got = QuickTextParser.parse(c.input, defaultCurrency: .vnd)
        guard c.ok else {
            #expect(got == nil)
            return
        }
        let want = c.items ?? []
        #expect(got?.count == want.count)
        for (g, w) in zip(got ?? [], want) {
            #expect(g.description == w.description)
            #expect(g.money.minor == w.minor)
            #expect(g.money.currency.code == w.currency)
        }
    }
}
