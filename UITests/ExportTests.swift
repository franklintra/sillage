import XCTest

/// Seeds Apple Health with made-up data, gives the permission, waits for the sync and the exports, and takes a
/// picture of each screen. The workflow then reads the files the app wrote, with Tools/check-simulator.py.
///
/// The tests run in the order of their names, and the later ones use the data of the first.
@MainActor
final class ExportTests: XCTestCase {
    private let app = XCUIApplication()

    func test1Export() {
        app.launchEnvironment["SILLAGE_SEED"] = "history"
        app.launch()
        allow()
        open(tab: "Sync")
        let finished = element("done").waitForExistence(timeout: 600)
        picture("sync")
        XCTAssertTrue(finished, "the past days were not all written")
        app.staticTexts["Measures"].firstMatch.tap()
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 10))
        picture("sync-measures")
        XCTAssertTrue(element("seeded").waitForExistence(timeout: 600), "the exports did not end")
    }

    func test2Screens() {
        app.launch()
        open(tab: "Overview")
        XCTAssertTrue(card("Steps").waitForExistence(timeout: 60), "no card on the overview")
        picture("overview")
        scroll("overview", pages: 3)
        open(tab: "Overview")
        tapCard("Steps")
        XCTAssertTrue(app.buttons["All values"].waitForExistence(timeout: 30))
        picture("measure")
        back()
        tapCard("Resting heart rate")
        XCTAssertTrue(app.buttons["All values"].waitForExistence(timeout: 30))
        picture("measure-line")
        app.buttons["Week"].firstMatch.tap()
        wait(3)
        picture("measure-week")
        back()
        tapCard("Training")
        XCTAssertTrue(app.staticTexts["Fitness and fatigue"].waitForExistence(timeout: 30))
        picture("training")
        scroll("training", pages: 3)
        back()
        app.buttons["All measures"].firstMatch.reveal(in: app).tap()
        wait(8)
        picture("measures")
        app.staticTexts["Menstrual flow"].firstMatch.reveal(in: app).tap()
        XCTAssertTrue(app.staticTexts["Entries"].waitForExistence(timeout: 30), "a period without a level is no data")
        picture("measure-entries")
        scroll("measure-entries", pages: 1)

        open(tab: "Workouts")
        XCTAssertTrue(workout("Running").waitForExistence(timeout: 60), "no workout in the list")
        picture("workouts")
        workout("Strength Training").reveal(in: app).tap()
        app.navigationBars.buttons["Export"].firstMatch.tap()
        XCTAssertTrue(app.buttons["FIT"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["GPX"].exists, "GPX without a route")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        wait(1)
        back()
        // The second run has a loop for a route; the first one is a straight line.
        app.cells.containing(running("Running")).element(boundBy: 1).reveal(in: app).tap()
        XCTAssertTrue(app.buttons["Map of the route"].waitForExistence(timeout: 30), "no map")
        wait(8)     // the map loads from the network
        picture("workout")
        scroll("workout", pages: 3)
        app.navigationBars.buttons["Export"].firstMatch.tap()
        XCTAssertTrue(app.buttons["GPX"].waitForExistence(timeout: 10))
        picture("workout-export")
        app.buttons["GPX"].firstMatch.tap()
        let shared = isSharing()
        picture("workout-share")
        XCTAssertTrue(shared, "the share sheet did not open")
    }

    func test3ExportForm() {
        app.launch()
        open(tab: "Export")
        XCTAssertTrue(element("export").waitForExistence(timeout: 30))
        picture("export")
        scroll("export", pages: 1)
        element("export").tap()
        let share = app.buttons["Share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 120), "the form made no file")
        picture("export-ready")
        share.tap()
        let shared = isSharing()
        picture("export-share")
        XCTAssertTrue(shared, "the share sheet did not open")
    }

    func test4FrenchAndDark() {
        app.launchEnvironment["SILLAGE_DARK"] = "1"
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launchEnvironment["SILLAGE_SEED"] = "report"
        app.launch()
        open(tab: "Aperçu")
        XCTAssertTrue(card("Pas").waitForExistence(timeout: 60), "no card on the overview")
        picture("fr-overview")
        scroll("fr-overview", pages: 2)
        open(tab: "Aperçu")
        tapCard("Sommeil")
        XCTAssertTrue(app.buttons["Toutes les valeurs"].waitForExistence(timeout: 30))
        picture("fr-sleep")
        back()
        tapCard("Entraînement")
        wait(5)
        picture("fr-training")
        scroll("fr-training", pages: 3)
        back()
        app.buttons["Toutes les mesures"].firstMatch.reveal(in: app).tap()
        wait(8)
        picture("fr-measures")
        open(tab: "Séances")
        XCTAssertTrue(workout("Course à pied").waitForExistence(timeout: 60))
        picture("fr-workouts")
        app.cells.containing(running("Course à pied")).element(boundBy: 0).tap()
        wait(12)
        picture("fr-workout")
        scroll("fr-workout", pages: 3)
        open(tab: "Exporter")
        wait(2)
        picture("fr-export")
        app.staticTexts["Format"].firstMatch.tap()
        wait(2)
        picture("fr-formats")
        back()
        app.swipeUp()       // from under the button at the bottom
        app.staticTexts["Mesures"].firstMatch.reveal(in: app).tap()
        wait(2)
        picture("fr-export-measures")
        open(tab: "Synchro")
        wait(2)
        picture("fr-sync")
        XCTAssertTrue(element("seeded").waitForExistence(timeout: 300), "no report in French")
    }

    /// Only pictures: the gallery of the widgets belongs to iOS, and its buttons change with the versions.
    func test5Widgets() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home)
        wait(2)
        XCUIDevice.shared.press(.home)
        wait(2)
        for (index, name) in ["Measure", "Last workout", "Form"].enumerated() {
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5)
            guard tap(home.buttons["Edit"]), tap(home.buttons["Add Widget"]) else { break }
            let search = home.searchFields.firstMatch
            guard tap(search) else { break }
            search.typeText("Sillage")
            wait(3)
            picture("widgets-search")
            guard tap(home.cells.matching(NSPredicate(format: "label CONTAINS 'Sillage'")).firstMatch) || tap(home.staticTexts["Sillage"].firstMatch) else { break }
            wait(2)
            // Small and medium measure, small and medium workout, form.
            for _ in 0..<[1, 3, 4][index] { home.swipeLeft(); wait(1) }
            picture("widget-\(name)")
            _ = tap(home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch)
            wait(2)
            _ = tap(home.buttons["Done"])
        }
        wait(10)
        picture("widgets-home")
        if home.buttons.count == 0 { print(home.debugDescription) }
    }

    // MARK: - Helpers

    private func isSharing() -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Copy', 'AirDrop', 'Reminders'} OR identifier == 'ActivityListView'"))
            .firstMatch.waitForExistence(timeout: 30) && settled()
    }

    /// The sheet is in the tree before it is on the screen.
    private func settled() -> Bool { wait(4); return true }

    private func tap(_ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 8), element.isHittable else {
            picture("widgets-stuck")
            print("widgets: stopped before", element)
            return false
        }
        element.tap()
        return true
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func running(_ name: String) -> NSPredicate { NSPredicate(format: "label BEGINSWITH %@", name) }
    private func workout(_ name: String) -> XCUIElement { app.cells.containing(running(name)).firstMatch }
    private func card(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
    private func wait(_ seconds: Double) { RunLoop.current.run(until: .now.addingTimeInterval(seconds)) }
    private func open(tab: String) {
        let button = app.tabBars.buttons[tab].firstMatch
        if button.waitForExistence(timeout: 30) { button.tap() } else { XCTFail("no tab \(tab)") }
    }
    private func back() {
        app.navigationBars.buttons.firstMatch.tap()
        wait(1)
    }
    private func tapCard(_ title: String) { card(title).reveal(in: app).tap() }
    private func scroll(_ name: String, pages: Int) {
        for page in 1...pages {
            app.swipeUp(velocity: .slow)
            wait(1.5)
            picture("\(name)-\(page + 1)")
        }
    }

    /// The sheet of Apple Health: everything on, then allow. It can come more than once.
    private func allow() {
        let hosts = [app, XCUIApplication(bundleIdentifier: "com.apple.HealthPrivacyService")]
        let end = Date.now.addingTimeInterval(120)
        while Date.now < end {
            for host in hosts {
                for name in ["Turn On All", "UIA.Health.AllCategoryButton"] {
                    let all = host.descendants(matching: .any)[name].firstMatch
                    if all.exists, all.isHittable { all.tap() }
                }
                let button = host.buttons["Allow"].firstMatch
                if button.exists, button.isEnabled, button.isHittable { button.tap() }
            }
            if app.tabBars.firstMatch.exists, app.tabBars.buttons["Sync"].firstMatch.isHittable { return }
            wait(1)
        }
        picture("sheet")
        print(app.debugDescription)
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        (shot.name, shot.lifetime) = (name, .keepAlways)
        add(shot)
    }
}

private extension XCUIElement {
    /// Scrolls until it can be tapped: up to the top first, because the page can be anywhere.
    @MainActor func reveal(in app: XCUIApplication) -> XCUIElement {
        for _ in 0..<5 where !(exists && isHittable) { app.swipeDown() }
        for _ in 0..<12 where !(exists && isHittable) { app.swipeUp(velocity: .slow) }
        return self
    }
}
