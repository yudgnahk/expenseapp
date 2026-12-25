import XCTest

/// Scratch, not for merging: adds the real widgets to the simulator's Home Screen and uses them.
final class WidgetUITests: XCTestCase {
    let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    func say(_ text: String) { print("CHECK: " + text) }
    /// Read from one snapshot: asking element by element is slow and fails when the screen changes.
    func labels(_ e: XCUIApplication) -> String {
        let found = e.debugDescription.matches(of: #/label: '([^']*)'/#).map { String($0.1) }.filter { !$0.isEmpty }
        return Array(Set(found)).sorted().joined(separator: " | ")
    }
    func open() {
        app.launchArguments = ["-AppleLanguages", "(en)"]
        app.launch()
        let start = app.buttons["Get started"]
        if start.waitForExistence(timeout: 8) { start.tap() }
    }

    func test1_logAndAddWidgets() throws {
        open()
        let field = app.textFields.firstMatch
        XCTAssert(field.waitForExistence(timeout: 10))
        for text in ["coffee 35k", "lunch 82k"] { field.tap(); field.typeText(text + "\n"); sleep(1) }
        shot("app-overview")
        XCUIDevice.shared.press(.home); sleep(2)
        for page in ["small", "medium"] { addWidget(page) }
        XCUIDevice.shared.press(.home); sleep(5)
        shot("home-with-widgets")
        say("home labels: " + labels(home))

        let coffee = home.descendants(matching: .any).matching(NSPredicate(format: "label == 'Coffee'")).firstMatch
        say("medium has Coffee: \(coffee.exists)")
        if coffee.exists {
            coffee.tap()
            let sheet = app.staticTexts["New transaction"]
            say("tap on Coffee opened the form: \(sheet.waitForExistence(timeout: 10))"); sleep(1)
            say("Coffee chosen: \(app.buttons["Coffee"].isSelected)")
            shot("after-tapping-coffee")
            if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        }
        // A new entry must reach the widget.
        field.tap(); field.typeText("groceries 100k\n"); sleep(2)
        XCUIDevice.shared.press(.home); sleep(6)
        shot("home-after-new-entry")
        say("home labels after: " + labels(home))
        // Cold start from a widget.
        app.terminate(); sleep(1)
        XCUIDevice.shared.press(.home); sleep(1)
        if coffee.exists {
            coffee.tap()
            say("cold start opened the form: \(app.staticTexts["New transaction"].waitForExistence(timeout: 15))"); sleep(1)
            say("cold start Coffee chosen: \(app.buttons["Coffee"].isSelected)")
            shot("cold-start-from-widget")
        }
    }

    func addWidget(_ size: String) {
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5); sleep(1)
        let edit = home.buttons["Edit"]
        guard edit.waitForExistence(timeout: 5) else { say("no Edit button: " + labels(home)); shot("no-edit"); return }
        edit.tap()
        let addWidget = home.buttons["Add Widget"]
        guard addWidget.waitForExistence(timeout: 5) else { say("no Add Widget: " + labels(home)); shot("no-add"); return }
        addWidget.tap()
        let search = home.searchFields.firstMatch
        guard search.waitForExistence(timeout: 10) else { say("no search: " + labels(home)); shot("no-search"); return }
        search.tap(); search.typeText("ExpenseApp"); sleep(3)
        shot("gallery-search-\(size)")
        let hit = home.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'ExpenseApp' AND elementType != 49")).allElementsBoundByIndex
        say("gallery hits: \(hit.map { "\($0.elementType.rawValue):\($0.label):\($0.isHittable)" })")
        let row = home.cells.matching(NSPredicate(format: "label CONTAINS 'ExpenseApp'")).firstMatch
        if row.exists { row.tap() } else if let last = hit.last(where: { $0.isHittable && $0.frame.minY > 120 }) { last.tap() }
        sleep(3)
        if size == "medium" { home.swipeLeft(); sleep(2) }
        shot("gallery-\(size)")
        say("gallery \(size): " + labels(home))
        let confirm = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last { $0.isHittable }
        if let confirm { confirm.tap() } else { say("no confirm button") }
        sleep(2)
        if home.buttons["Done"].exists { home.buttons["Done"].tap() }
        sleep(1)
    }

    /// A link that comes while another sheet is open must not break the log button.
    func test2_linkWhileAnotherSheetIsOpen() throws {
        open()
        app.tabBars.buttons["Settings"].tap()
        let pro = app.buttons["Upgrade to Pro"]
        for _ in 0..<4 where !pro.isHittable { app.swipeUp() }
        shot("settings")
        say("settings labels: " + labels(app))
        pro.tap(); sleep(1)
        app.open(URL(string: "expenseapp://log")!); sleep(3)
        shot("link-over-sheet")
        say("form over the other sheet: \(app.staticTexts["New transaction"].exists)")
        if app.buttons["Close"].exists { app.buttons["Close"].tap(); sleep(3) }
        shot("link-after-closing-sheet")
        say("form after closing it: \(app.staticTexts["New transaction"].exists)")
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap(); sleep(1) }
        app.tabBars.buttons["Overview"].tap(); sleep(1)
        app.navigationBars.buttons["Log"].tap(); sleep(2)
        say("log button still works: \(app.staticTexts["New transaction"].exists)")
    }

    func test3_lockHidesAmounts() throws {
        open()
        app.tabBars.buttons["Settings"].tap()
        let lock = app.buttons["App lock"]
        for _ in 0..<4 where !lock.isHittable { app.swipeUp() }
        lock.tap()
        app.switches.firstMatch.switches.firstMatch.tap(); sleep(1)
        shot("lock-pin")
        for _ in 0..<2 { for d in [1, 2, 3, 4, 5, 6] { app.buttons["\(d)"].tap() }; sleep(1) }
        shot("lock-on")
        XCUIDevice.shared.press(.home); sleep(6)
        shot("home-while-locked")
        say("home labels while locked: " + labels(home))
        app.terminate(); sleep(1)
        app.open(URL(string: "expenseapp://log")!); sleep(4)
        shot("link-while-locked")
        say("form before the PIN: \(app.staticTexts["New transaction"].exists)")
        for d in [1, 2, 3, 4, 5, 6] { app.buttons["\(d)"].tap() }
        say("form after the PIN: \(app.staticTexts["New transaction"].waitForExistence(timeout: 8))")
        shot("link-after-pin")
    }
}
