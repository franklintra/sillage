import XCTest

/// Seeds Apple Health with made-up workouts, gives the permission and waits for the export. The
/// workflow then reads the files the app wrote, with Tools/check-simulator.py.
@MainActor
final class ExportTests: XCTestCase {
    func testExportsEverything() {
        let app = XCUIApplication()
        app.launchEnvironment["SILLAGE_SEED"] = "1"
        app.launch()
        allow(app)
        let done = app.descendants(matching: .any)["done"].firstMatch
        let finished = done.waitForExistence(timeout: 240)
        picture(app, "home")
        XCTAssertTrue(finished, "the past days were not all written")
        app.staticTexts["Measures"].firstMatch.tap()
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 10))
        picture(app, "measures")
    }

    /// The sheet of Apple Health: everything on, then allow. It can come more than once.
    private func allow(_ app: XCUIApplication) {
        let hosts = [app, XCUIApplication(bundleIdentifier: "com.apple.HealthPrivacyService")]
        let end = Date.now.addingTimeInterval(90)
        var allowed = false
        while Date.now < end {
            for host in hosts {
                for name in ["Turn On All", "UIA.Health.AllCategoryButton"] {
                    let all = host.descendants(matching: .any)[name].firstMatch
                    if all.exists, all.isHittable { all.tap() }
                }
                let button = host.buttons["Allow"].firstMatch
                if button.exists, button.isEnabled, button.isHittable { button.tap(); allowed = true }
            }
            if allowed, app.descendants(matching: .any)["workouts"].firstMatch.exists { return }
            RunLoop.current.run(until: .now.addingTimeInterval(1))
        }
        picture(app, "sheet")
        print(app.debugDescription)
    }

    private func picture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        (shot.name, shot.lifetime) = (name, .keepAlways)
        add(shot)
    }
}
