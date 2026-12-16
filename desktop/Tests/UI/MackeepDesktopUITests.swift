import XCTest

/// The UI tests of the application.
final class MackeepDesktopUITests: XCTestCase {
    private let application = XCUIApplication(bundleIdentifier: "com.joynik.mackeep.testing")
    private var directory: URL!
    private var instance: NSRunningApplication?
    private var window: XCUIElement { application.windows.firstMatch }

    override func setUpWithError() throws {
        // Both the runner and test app need access; the runner's container is private.
        directory = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(
            "mackeep-ui-\(UUID().uuidString)")
        let tool = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "mackeep-cli", withExtension: "sh"))
        application.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        application.launchEnvironment = [
            "MACKEEP_TESTING": "1", "MACKEEP_TEST_HOME": directory.path,
            "MACKEEP_TEST_CLI": tool.path
        ]
    }

    override func tearDownWithError() throws {
        guard let instance, !instance.isTerminated else { return }
        if NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.joynik.mackeep.testing"
        ).map(\.processIdentifier) == [instance.processIdentifier] {
            application.terminate()
        } else {
            instance.terminate()
        }
        let stopped = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in instance.isTerminated }, object: instance)
        XCTAssertEqual(
            XCTWaiter.wait(for: [stopped], timeout: 8), .completed,
            "Mackeep did not exit. Do not start another instance.")
    }

    private func startTheApplication() throws {
        var products = Bundle(for: Self.self).bundleURL
        while products.pathComponents.count > 1 && products.lastPathComponent != "Debug" {
            products.deleteLastPathComponent()
        }
        let app = products.appendingPathComponent("Mackeep.app")
        guard Bundle(url: app)?.bundleIdentifier == "com.joynik.mackeep.testing" else {
            throw XCTSkip(
                "Build UI tests with MACKEEP_BUNDLE_IDENTIFIER=com.joynik.mackeep.testing")
        }
        let running = NSWorkspace.shared.runningApplications.contains {
            !$0.isTerminated
                && ($0.executableURL?.lastPathComponent == "Mackeep"
                    || $0.bundleIdentifier == "com.joynik.mackeep.testing")
        }
        guard !running else {
            throw NSError(
                domain: "MackeepUITests", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Mackeep is already running. Refusing to open a second instance."
                ])
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = false
        configuration.arguments = application.launchArguments
        for (key, value) in application.launchEnvironment.sorted(by: { $0.key < $1.key }) {
            configuration.arguments += ["-" + key, value]
        }
        configuration.environment = application.launchEnvironment
        let launched = expectation(description: "Test application launched")
        var failure: Error?
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { app, error in
            self.instance = app
            failure = error
            launched.fulfill()
        }
        wait(for: [launched], timeout: 20)
        if let failure { throw failure }
        XCTAssertTrue(window.waitForExistence(timeout: 20))
        waitForTheApplication()
    }

    private func waitForTheApplication() {
        instance?.activate(options: [.activateAllWindows])
        XCTAssertTrue(application.wait(for: .runningForeground, timeout: 10))
    }

    func testTheWindowOpens() throws {
        try startTheApplication()

        XCTAssertTrue(window.waitForExistence(timeout: 30))
    }

    func testResizeBrowser() throws {
        try startTheApplication()
        let divider = application.descendants(matching: .any)["workspace.divider"]
        XCTAssertTrue(divider.waitForExistence(timeout: 20))
        waitForTheApplication()
        let before = divider.frame.midX
        let center = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let distance: CGFloat = before - window.frame.minX > 580 ? -48 : 48
        center.click(forDuration: 0.2, thenDragTo: center.withOffset(CGVector(dx: distance, dy: 0)))
        XCTAssertEqual(divider.frame.midX, before + distance, accuracy: 4)
        divider.doubleClick()
    }

    func testTheLibraryAndTheSettings() throws {
        try startTheApplication()

        XCTAssertTrue(window.waitForExistence(timeout: 30))

        // The library is opened with the button of the toolbar
        let button: XCUIElement = application.buttons
            .matching(identifier: "applications.library.button")
            .firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        waitForTheApplication()
        button.click()

        // The applications of Mackeep are in the library
        let library = application.windows.containing(
            .any, identifier: "applications.library.window"
        ).firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 20))

        // The independent library window has standard macOS window controls.
        let close = library.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(close.waitForExistence(timeout: 20))
        waitForTheApplication()
        close.click()

        XCTAssertTrue(library.waitForNonExistence(timeout: 20))

        // The settings are in the sidebar
        let item = application.buttons["sidebar.settings"]
        XCTAssertTrue(item.waitForExistence(timeout: 20))

        // The click needs the application to be in front
        waitForTheApplication()
        item.click()

        // The folder of the applications of the user is shown
        let folders: XCUIElementQuery = application.staticTexts
            .matching(identifier: "settings.customAppsDir")
        XCTAssertTrue(folders.element(boundBy: 0).waitForExistence(timeout: 20))

        // It is shown only once, the XDG location is not shown
        XCTAssertEqual(folders.count, 1)
        XCTAssertEqual(
            folders.element(boundBy: 0).value as? String,
            directory.appendingPathComponent(".mackeep").path)
    }
    func testCreatingAnApplicationOpensItsEditor() throws {
        try startTheApplication()
        let create = application.buttons["applications.create.button"]
        XCTAssertTrue(create.waitForExistence(timeout: 8), application.debugDescription)
        waitForTheApplication()
        create.click()
        let identifier = application.textFields["editor.create.identifier"]
        guard identifier.waitForExistence(timeout: 10) else {
            let errors = application.sheets.staticTexts.allElementsBoundByIndex.map {
                $0.value as? String ?? $0.label
            }
            XCTFail(errors.joined(separator: "\n") + "\n" + application.debugDescription)
            return
        }
        identifier.click()
        identifier.typeText("new-app")
        XCTAssertEqual(identifier.value as? String, "new-app")
        let name = application.textFields["editor.create.name"]
        name.click()
        name.typeText("New App")
        XCTAssertEqual(name.value as? String, "New App")
        application.buttons["editor.create.confirm"].click()
        XCTAssertTrue(application.windows["New App"].waitForExistence(timeout: 20))
    }

}
