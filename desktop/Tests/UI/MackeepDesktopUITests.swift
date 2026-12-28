import XCTest

/// The UI tests of the application.
final class MackeepDesktopUITests: XCTestCase {
    private var application = XCUIApplication(bundleIdentifier: "com.joynik.mackeep.testing")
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
        // LaunchServices can strip environment overrides from sandboxed callers.
        let target = XCUIApplication(url: app)
        target.launchArguments = application.launchArguments
        target.launchEnvironment = application.launchEnvironment
        application = target
        target.launch()
        let runningApp = try XCTUnwrap(
            NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.joynik.mackeep.testing"
            ).first)
        instance = runningApp
        if !window.exists {
            // XCTest can start a process without sending the macOS reopen event.
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = false
            let reopened = expectation(description: "Show the existing test application")
            NSWorkspace.shared.openApplication(at: app, configuration: config) { app, error in
                XCTAssertNil(error)
                XCTAssertEqual(app?.processIdentifier, runningApp.processIdentifier)
                reopened.fulfill()
            }
            wait(for: [reopened], timeout: 20)
        }
        XCTAssertTrue(window.waitForExistence(timeout: 20))
        waitForTheApplication()
    }

    private func waitForTheApplication() {
        instance?.activate(options: [.activateAllWindows])
        XCTAssertTrue(application.wait(for: .runningForeground, timeout: 10))
    }

    func testBackupAndConfirmedRestoreWithRealCLI() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/round-trip.sh")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: fixture.path))
        application.launchEnvironment["MACKEEP_TEST_CLI"] = fixture.path
        try startTheApplication()
        let section = application.buttons["sidebar.backup"]
        guard section.waitForExistence(timeout: 10) else {
            if window.exists { add(XCTAttachment(screenshot: window.screenshot())) }
            XCTFail(application.debugDescription)
            return
        }
        section.click()
        let backup = application.buttons["backup.run"]
        XCTAssertTrue(backup.waitForExistence(timeout: 10))
        backup.click()
        let success = application.descendants(matching: .any)["backup.success"]
        XCTAssertTrue(success.waitForExistence(timeout: 15))
        application.buttons["backup.restore"].click()
        for id in ["restore.all", "restore.options", "restore.preview"] {
            let button = application.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 15))
            button.click()
        }
        let confirm = application.buttons["backup.restore.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        XCTAssertFalse(success.exists)
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10))
        XCTAssertTrue(success.waitForExistence(timeout: 15))
    }

    func testSelectiveRestoreFromApplicationMenuWithRealCLI() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/round-trip.sh")
        application.launchEnvironment["MACKEEP_TEST_CLI"] = fixture.path
        try startTheApplication()
        for id in ["sidebar.backup", "backup.run"] {
            let button = application.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.click()
        }
        let success = application.descendants(matching: .any)["backup.success"]
        XCTAssertTrue(success.waitForExistence(timeout: 15))
        application.buttons["sidebar.applications"].click()
        let row = application.staticTexts.matching(identifier: "applications.list.item")
            .matching(NSPredicate(format: "label == 'Demo' OR value == 'Demo'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.rightClick()
        let restore = application.menuItems["Restore…"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.click()
        for id in ["restore.options", "restore.preview", "backup.restore.confirm"] {
            let button = application.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 15))
            XCTAssertFalse(success.exists)
            button.click()
        }
        XCTAssertTrue(
            application.buttons["backup.restore.confirm"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(success.waitForExistence(timeout: 15))
    }

    func testTemplateWindowCreatesTemplateWithRealCLI() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/templates.sh")
        application.launchEnvironment["MACKEEP_TEST_CLI"] = fixture.path
        try startTheApplication()
        for id in ["sidebar.projects", "projects.templates", "templates.create"] {
            let button = application.buttons[id]
            guard button.waitForExistence(timeout: 10) else {
                XCTFail("Missing \(id): \(application.debugDescription)")
                return
            }
            button.click()
        }
        let name = application.textFields["templates.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Base")
        let files = application.textFields["paths.input"]
        XCTAssertTrue(files.waitForExistence(timeout: 5))
        files.click()
        files.typeText(".env")
        application.buttons["paths.add"].click()
        XCTAssertTrue(application.staticTexts[".env"].waitForExistence(timeout: 5))
        let mask = application.textFields["exclusions.input"]
        mask.click()
        mask.typeText("cache")
        application.buttons["exclusions.add"].click()
        XCTAssertTrue(application.staticTexts["cache"].waitForExistence(timeout: 5))
        mask.scroll(byDeltaX: 0, deltaY: -800)
        let first = application.checkBoxes["Alpha"]
        let second = application.checkBoxes["Bravo"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), application.debugDescription)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        first.click()
        XCTAssertEqual(first.frame.midY, second.frame.midY, accuracy: 3)
        XCTAssertGreaterThan(second.frame.minX, first.frame.minX)
        application.buttons["templates.save"].click()
        XCTAssertTrue(application.staticTexts["Base"].waitForExistence(timeout: 10))
        let templates = application.windows["Templates"]
        templates.buttons["Edit"].firstMatch.click()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.scroll(byDeltaX: 0, deltaY: -800)
        XCTAssertTrue(first.waitForExistence(timeout: 5), application.debugDescription)
        XCTAssertEqual(first.value as? Int, 1)
        XCTAssertEqual(second.value as? Int, 0)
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
}

extension MackeepDesktopUITests {
    func testCreatingAnApplicationOpensItsEditor() throws {
        // Read the saved display name from the definition in the disposable HOME.
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/round-trip.sh")
        application.launchEnvironment["MACKEEP_TEST_CLI"] = fixture.path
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
        let editor = application.windows["New App"]
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        checkSaveActions(name: application.textFields["editor.name"], newName: "Saved App")
        XCTAssertTrue(application.windows["Saved App"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(window.exists)
        XCTAssertTrue(application.staticTexts["Saved App"].firstMatch.waitForExistence(timeout: 10))
    }

    func testProjectSaveAndClose() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/templates.sh")
        application.launchEnvironment["MACKEEP_TEST_CLI"] = fixture.path
        try startTheApplication()
        for id in ["sidebar.projects", "projects.create.button"] {
            let button = application.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.click()
        }
        let name = application.textFields["projects.editor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Draft")
        let root = application.textFields["projects.editor.root"]
        root.click()
        root.typeText(directory.appendingPathComponent("Echo").path)
        checkSaveActions(name: name, newName: "Echo")
        XCTAssertTrue(name.waitForNonExistence(timeout: 10))
        XCTAssertTrue(application.staticTexts["Echo"].firstMatch.waitForExistence(timeout: 5))
    }

    private func checkSaveActions(name: XCUIElement, newName: String) {
        let save = application.buttons["editor.save"]
        let close = application.buttons["editor.saveAndClose"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.click()
        XCTAssertTrue(close.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        // Only Save and Close can persist this second edit.
        XCTAssertTrue(name.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText(newName)
        XCTAssertEqual(name.value as? String, newName)
        close.click()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
    }

}
