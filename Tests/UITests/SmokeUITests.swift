import XCTest

final class SmokeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testLaunchAndVisitEveryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 15))
        for (tab, title) in [("Languages", "Languages"), ("Speak", "Speak"), ("Heritage", "Heritage"), ("Profile", "Profile"), ("Today", "Today")] {
            tabs.buttons[tab].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "\(title) did not appear")
        }
    }

    func testOpenALessonAndStartPractice() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset"]
        app.launch()
        app.tabBars.buttons["Languages"].tap()
        let french = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'French'")).firstMatch
        XCTAssertTrue(french.waitForExistence(timeout: 10))
        french.tap()
        let unit = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Greetings & Courtesy'")).firstMatch
        for _ in 0..<6 where !(unit.exists && unit.isHittable) { app.swipeUp() }
        guard unit.waitForExistence(timeout: 5) else { return XCTFail("First unit not visible") }
        unit.tap()
        let start = app.buttons["start-practice"]
        for _ in 0..<12 where !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["continue"].waitForExistence(timeout: 5))
    }
}
