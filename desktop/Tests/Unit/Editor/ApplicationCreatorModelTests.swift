import XCTest

@testable import MackeepDesktop

/// The tests of the creation of an application.
@MainActor
final class ApplicationCreatorModelTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mackeep-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The content of the config file of an application.
    nonisolated static let config: String = """
        # The name of the application
        [application]
        name = Test App

        [configuration_files]
        .testrc
        """

    /// An application of the database.
    private func application(name: String, path: String) -> MackeepApplication {
        MackeepApplication(
            schemaVersion: 4,
            name: name,
            displayName: name.capitalized,
            source: .builtin,
            cfgPath: path,
            files: [],
            xdgFiles: [],
            exclude: [],
            xdgExclude: [],
            error: nil
        )
    }

    func testTheIdentifierIsCleaned() {
        let model: ApplicationCreatorModel = ApplicationCreatorModel(directory: directory)

        model.name = "My App-2_x"

        XCTAssertEqual(model.name, "myapp-2_x")

        model.name = "Привет"
        XCTAssertEqual(model.name, "")
    }

    func testIdentifierFollowsTheTitleUntilEdited() {
        let model = ApplicationCreatorModel(directory: directory)
        model.displayName = "  New   App  "
        XCTAssertEqual(model.name, "new-app")
        model.displayName = "Мой редактор"
        XCTAssertEqual(model.name, "moj-redaktor")
        model.name = "My_ID"
        model.displayName = "New Title"
        XCTAssertEqual(model.name, "my_id")
        model.name = ""
        model.displayName = "Next Title"
        XCTAssertEqual(model.name, "next-title")
    }

    func testAutomaticIdentifierSkipsTakenVariants() {
        let model = ApplicationCreatorModel(directory: directory)
        model.validate(existing: ["notes", "notes-custom", "notes-custom-2"])
        model.displayName = "Notes"
        XCTAssertEqual(model.name, "notes-custom-3")
        XCTAssertTrue(model.canCreate)
        model.displayName = ""
        XCTAssertEqual(model.name, "")
        XCTAssertFalse(model.canCreate)
    }

    func testLibraryTitleSuggestsAnIndependentFile() throws {
        let model = ApplicationCreatorModel(directory: directory)
        model.validate(existing: [], library: ["vscode": "Visual Studio Code"])
        model.displayName = "Visual Studio Code"
        XCTAssertEqual(model.name, "vscode-custom")
        XCTAssertTrue(model.canCreate)
        let issue = try XCTUnwrap(model.issues.first)
        XCTAssertEqual(issue.severity, .warning)
        XCTAssertTrue(issue.message.contains("Visual Studio Code"))
        XCTAssertTrue(issue.message.contains("vscode-custom"))
        XCTAssertEqual(try model.create(), "vscode-custom")
        let file = directory.appendingPathComponent("vscode-custom.cfg")
        let saved = try INIFile.load(from: file)
        XCTAssertEqual(saved.value(forKey: "name", inSection: "application"), "Visual Studio Code")
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("vscode.cfg").path))
    }

    func testManualLibraryIdentifierDoesNotRewriteInputOrOverwriteFiles() throws {
        let model = ApplicationCreatorModel(directory: directory)
        let existing = directory.appendingPathComponent("vim-custom.cfg")
        try Self.config.write(to: existing, atomically: true, encoding: .utf8)
        model.validate(existing: ["vim-custom"], library: ["vim": "Vim"])
        model.name = "vim"
        XCTAssertEqual(model.name, "vim")
        XCTAssertTrue(model.canCreate)
        XCTAssertTrue(try XCTUnwrap(model.issues.first).message.contains("vim-custom-2"))
        XCTAssertEqual(try model.create(), "vim-custom-2")
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), Self.config)
        XCTAssertThrowsError(try model.create())
    }

    func testCatalogRefreshKeepsManualIdentifierAndUpdatesWarnings() throws {
        let model = ApplicationCreatorModel(directory: directory)
        model.displayName = "VIM"
        XCTAssertEqual(model.name, "vim")
        model.validate(existing: ["vim-custom"], library: ["vim": "Vim"])
        XCTAssertEqual(model.name, "vim-custom-2")
        model.name = "my-vim"
        XCTAssertTrue(model.canCreate)
        XCTAssertTrue(try XCTUnwrap(model.issues.first).message.contains("my-vim"))
        model.displayName = "Personal editor"
        XCTAssertTrue(model.issues.isEmpty)
        model.validate(existing: ["my-vim"])
        XCTAssertEqual(model.name, "my-vim")
        XCTAssertFalse(model.canCreate)
        XCTAssertThrowsError(try model.create())
    }

    func testCopyStartsWithAnAvailableIdentifier() {
        let source = application(name: "vim", path: "vim.cfg")
        let model = ApplicationCreatorModel(directory: directory, source: source)
        model.displayName = "Vim (copy)"
        model.validate(existing: ["vim-copy"], library: ["vim": "Vim"])
        XCTAssertEqual(model.name, "vim-copy-2")
        model.name = "my-editor"
        XCTAssertEqual(model.name, "my-editor")
    }

    func testTheApplicationIsCreated() throws {
        let model: ApplicationCreatorModel = ApplicationCreatorModel(directory: directory)
        model.name = "test-app"
        model.displayName = "Test App"

        let identifier: String = try model.create()

        XCTAssertEqual(identifier, "test-app")
        let url: URL = directory.appendingPathComponent("test-app.cfg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let document: INIDocument = try INIFile.load(from: url)
        XCTAssertEqual(document.value(forKey: "name", inSection: "application"), "Test App")
    }

    func testTheApplicationIsCopied() throws {
        let source: URL = directory.appendingPathComponent("source.cfg")
        try ApplicationCreatorModelTests.config.write(
            to: source,
            atomically: true,
            encoding: .utf8
        )

        let model: ApplicationCreatorModel = ApplicationCreatorModel(
            directory: directory,
            source: application(name: "test-app", path: source.path)
        )
        model.name = "test-app-copy"
        model.displayName = "Test App (copy)"

        let identifier: String = try model.create()

        XCTAssertEqual(identifier, "test-app-copy")
        let url: URL = directory.appendingPathComponent("test-app-copy.cfg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        // The config of the source is copied, with the new name
        let document: INIDocument = try INIFile.load(from: url)
        XCTAssertEqual(
            document.value(forKey: "name", inSection: "application"),
            "Test App (copy)"
        )
        XCTAssertEqual(
            document.values(inSection: "configuration_files"),
            [".testrc"]
        )
    }
}
