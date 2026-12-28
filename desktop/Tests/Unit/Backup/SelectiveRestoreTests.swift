import XCTest

@testable import MackeepDesktop

final class SelectiveRestoreTests: XCTestCase {
    private let tree = RestoreTree(items: [
        RestoreItem(
            id: "my-editor", title: "Editor",
            files: [
                RestoreFile(path: "app/cache/a", size: 10, directory: false),
                RestoreFile(path: "app/settings", size: 5, directory: false)
            ]),
        RestoreItem(
            id: "project:123", title: "Editor",
            files: [
                RestoreFile(path: "Project/Editor/src/settings", size: 3, directory: false)
            ])
    ])

    func testContextSelectsOnlyTheRequestedOwnerAndResetsOnScopeChange() throws {
        var draft = RestoreDraft()
        draft.load(tree, owner: "my-editor")
        XCTAssertEqual(draft.category, .applications)
        XCTAssertEqual(draft.visible.first?.bytes, 15)
        XCTAssertEqual(draft.request.files, ["my-editor": ["app/cache/a", "app/settings"]])
        let folder = try XCTUnwrap(draft.visible.first?.children.first?.children.first)
        draft.toggle(folder.leaves)
        XCTAssertEqual(draft.request.files, ["my-editor": ["app/settings"]])
        draft.category = .projects
        XCTAssertTrue(draft.selected.isEmpty)
        XCTAssertEqual(draft.visible.first?.children.first?.title, "src")
        draft.load(tree, owner: "project:absent")
        XCTAssertTrue(draft.selected.isEmpty)
    }

    func testSearchSelectsOnlyMatchingLeavesAcrossOwners() {
        var draft = RestoreDraft()
        draft.load(tree, owner: nil)
        draft.query = "SETTINGS"
        XCTAssertEqual(draft.rows(draft.visible).filter { $0.depth == 2 }.count, 2)
        draft.toggle(Set(draft.visible.flatMap(\.leaves)))
        draft.query = ""
        XCTAssertEqual(
            draft.request.files,
            ["my-editor": ["app/settings"], "project:123": ["Project/Editor/src/settings"]])
    }

    @MainActor
    func testRestoreThroughCLIRequiresFreshConfirmationAndPreservesSibling() async throws {
        let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        for folder in [".mackeep", "storage/Mackeep", "app"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder),
                withIntermediateDirectories: true)
        }
        func write(_ path: String, _ text: String) throws {
            try text.write(to: home.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        func read(_ path: String) throws -> String {
            try String(contentsOf: home.appendingPathComponent(path), encoding: .utf8)
        }
        try write(
            ".mackeep.cfg",
            "[storage]\nengine = file_system\npath = \(home.path)/storage\n[applications_to_sync]\ndemo\n"
        )
        try write(".mackeep/demo.cfg", "[application]\nname = Demo\n[configuration_files]\napp\n")
        try write("app/a", "saved")
        try write("app/b", "saved")
        let cli = INICompatibilityTests.repository.appendingPathComponent(".venv/bin/mackeep-cli")
        let command = MackeepCommand(path: cli.path, home: home.path)
        _ = try command.run(["--json", "backup"])
        try write("app/a", "local")
        try write("app/b", "keep")
        let model = BackupModel(
            command: command,
            historyStore: HistoryStore(url: home.appendingPathComponent("history.json")))
        let catalog = try await model.restoreCatalog(archive: nil)
        XCTAssertEqual(catalog.items.first?.files.map(\.path), ["app/a", "app/b"])
        let selection = RestoreRequest(files: ["demo": ["app/a"]], policy: .replace)
        model.dryRunRestore(selection: selection)
        try await waitUntil("restore preview") { !model.isRunning }
        XCTAssertNil(model.presentedError)
        XCTAssertEqual(model.plan?.summary.restoreTotals?.replace, 1)
        try write("app/a", "changed")
        model.restore()
        try await waitUntil("recheck") { !model.isRunning }
        XCTAssertNotNil(model.presentedError)
        XCTAssertEqual(try read("app/a"), "changed")
        XCTAssertTrue(model.isPreview)
        model.restore()
        try await waitUntil("restore") { !model.isRunning }
        XCTAssertNil(model.presentedError)
        XCTAssertEqual(model.lastRun?.succeeded, true)
        XCTAssertEqual(model.lastRun?.files, 1)
        XCTAssertEqual(try read("app/a"), "saved")
        XCTAssertEqual(try read("app/b"), "keep")
    }
}
