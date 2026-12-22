import AppKit
import XCTest

@testable import MackeepDesktop

/// The tests of the model of the list of the applications.
@MainActor
final class ApplicationsModelTests: XCTestCase {
    /// An application of the database.
    func application(
        name: String,
        source: MackeepAppSource = .builtin,
        files: [MackeepPath] = [],
        displayName: String? = nil,
        error: String? = nil
    ) -> MackeepApplication {
        MackeepApplication(
            schemaVersion: 4,
            name: name,
            displayName: displayName ?? name.capitalized,
            source: source,
            cfgPath: "/Users/user/.mackeep/\(name).cfg",
            files: files,
            xdgFiles: [],
            exclude: [],
            xdgExclude: [],
            error: error
        )
    }

    /// A model with the given applications and the given config.
    private func model(
        applications: [MackeepApplication],
        sync: [String] = [],
        ignore: [String] = []
    ) -> ApplicationsModel {
        let model: ApplicationsModel = ApplicationsModel(command: nil)
        let document: INIDocument = INIDocument(
            text: """
                [applications_to_sync]
                \(sync.joined(separator: "\n"))

                [applications_to_ignore]
                \(ignore.joined(separator: "\n"))
                """
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "mackeep-tests-\(UUID().uuidString)/main.cfg")
        model.setConfig(MainConfig(url: url, document: document))
        model.setApplications(applications)
        return model
    }

    func testSizesCountNestedFilesOnceAndSkipDirectoryLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("data")
        try Data([1, 2, 3]).write(to: file)
        let alias = root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder)
        XCTAssertEqual(ApplicationsModel.combinedSize(of: [folder, file, alias]), 3)
    }

    func testTheListHoldsTheApplicationsOfTheUserAndTheAddedOnes() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "emacs", source: .custom),
                application(name: "zsh")
            ],
            sync: ["vim"]
        )

        XCTAssertEqual(
            model.listedApplications.map(\.name),
            ["emacs", "vim"]
        )
    }

    func testTheListIsSortedByDisplayName() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "b", displayName: "Zulu"),
                application(name: "a", displayName: "Alpha")
            ],
            sync: ["a", "b"]
        )

        XCTAssertEqual(
            model.visibleApplications.map(\.displayName),
            ["Alpha", "Zulu"]
        )
    }

    func testTheSearchFiltersTheList() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "emacs")
            ],
            sync: ["vim", "emacs"]
        )
        model.searchText = "vi"

        XCTAssertEqual(model.visibleApplications.map(\.name), ["vim"])

        model.searchText = "VIM"
        XCTAssertEqual(model.visibleApplications.map(\.name), ["vim"])

        model.searchText = "nothing"
        XCTAssertTrue(model.visibleApplications.isEmpty)
    }

    func testTheFilterKeepsTheCustomApplications() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "mine", source: .custom)
            ],
            sync: ["vim"]
        )
        model.filter = .custom

        XCTAssertEqual(model.visibleApplications.map(\.name), ["mine"])
    }

    func testTheFilterKeepsTheApplicationsOfTheLibrary() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "mine", source: .custom)
            ],
            sync: ["vim"]
        )
        model.filter = .library

        XCTAssertEqual(model.visibleApplications.map(\.name), ["vim"])
    }

    func testTheFilterKeepsTheEnabledApplications() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "emacs")
            ],
            sync: ["vim"],
            ignore: ["emacs"]
        )
        model.filter = .enabled

        XCTAssertEqual(model.visibleApplications.map(\.name), ["vim"])
    }

    func testTheFilterKeepsTheDisabledApplications() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "emacs")
            ],
            sync: ["vim"],
            ignore: ["emacs"]
        )
        model.filter = .disabled

        XCTAssertEqual(model.visibleApplications.map(\.name), ["emacs"])
    }

    func testTheCheckedApplicationsAreTheOnlyOnesBackedUp() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim"),
                application(name: "emacs")
            ],
            sync: ["vim"],
            ignore: ["emacs"]
        )

        XCTAssertTrue(model.isEnabled(model.applications[0]))
        XCTAssertFalse(model.isEnabled(model.applications[1]))
    }

    func testTheInstalledApplicationsAreKnown() {
        let model: ApplicationsModel = model(
            applications: [
                application(
                    name: "vim",
                    files: [MackeepPath(path: ".vimrc", exists: true, isDir: false)]
                ),
                application(name: "emacs")
            ]
        )

        XCTAssertTrue(model.isInstalled(model.applications[0]))
        XCTAssertFalse(model.isInstalled(model.applications[1]))
    }

    func testTheApplicationsOfTheLibraryAreNotInTheList() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim")
            ]
        )

        XCTAssertFalse(model.isListed(model.applications[0]))
        XCTAssertTrue(model.visibleApplications.isEmpty)
    }

    func testTheApplicationWithAnErrorIsStillInTheList() {
        let reason: String =
            "Invalid exclusion pattern in /Users/user/.mackeep/vim.cfg: unsupported absolute path: /absolute/path"
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim", error: reason),
                application(name: "emacs")
            ],
            sync: ["vim"]
        )

        // The application is still listed, the reason is known
        XCTAssertEqual(model.visibleApplications.count, 1)
        XCTAssertEqual(model.visibleApplications[0].name, "vim")
        XCTAssertEqual(model.visibleApplications[0].error, reason)
    }

    func testTheApplicationOfTheLibraryIsRemovedFromTheList() {
        let model: ApplicationsModel = model(
            applications: [
                application(name: "vim")
            ],
            sync: ["vim"]
        )

        model.delete(model.applications[0])

        XCTAssertFalse(model.isListed(model.applications[0]))
        XCTAssertTrue(model.visibleApplications.isEmpty)
    }

    func testTheApplicationOfTheLibraryIsAddedToTheList() async throws {
        let url: URL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mackeep-tests-\(UUID().uuidString)")
            .appendingPathComponent(".mackeep.cfg")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        try "[applications_to_sync]\n\n[applications_to_ignore]\n".write(
            to: url,
            atomically: true,
            encoding: .utf8
        )

        let model: ApplicationsModel = ApplicationsModel(command: nil)
        model.setConfig(MainConfig(url: url, document: try INIFile.load(from: url)))
        model.setApplications([application(name: "vim")])

        model.addToTheList(model.applications[0])

        XCTAssertTrue(model.isListed(model.applications[0]))
        XCTAssertTrue(model.isEnabled(model.applications[0]))

        await model.waitForPendingSaves()

        // The config file holds the application
        let saved: MainConfig = try MainConfig.load(from: url)
        XCTAssertEqual(saved.appsToSync, ["vim"])
        XCTAssertEqual(saved.appsToIgnore, [])
    }
}

final class DetailPathTests: XCTestCase {
    @MainActor
    func testMissingPathsHaveAvailableDistinctFileAndFolderIcons() {
        let file = DetailPath(MackeepPath(path: "settings.json", exists: false, isDir: false))
        let folder = DetailPath(MackeepPath(path: "Settings/", exists: false, isDir: false))
        XCTAssertNotEqual(file.icon, folder.icon)
        for item in [file, folder] {
            XCTAssertNotNil(
                NSImage(systemSymbolName: item.icon, accessibilityDescription: nil), item.icon)
        }
    }

    func testEditorOrderGroupsByPresenceTypeAndNaturalName() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        for folder in ["Z10", "Z2"] {
            try manager.createDirectory(
                at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data().write(to: root.appendingPathComponent("A.txt"))
        let names = ["B.txt", "Z10", "A.txt", "Missing/", "Z2"]
        let items = names.map { EditorPath(path: $0, projectRoot: root) }
        let expected = ["Z2", "Z10", "A.txt", "Missing/", "B.txt"]
        XCTAssertEqual(EditorPath.displayOrder(items).map(\.path), expected)
        XCTAssertEqual(
            names.map { DetailPath.exclusion($0, root: root) }.sorted().map(\.path), expected)
        XCTAssertEqual(
            EditorPath.displayOrder(items, previewAvailable: false).map(\.path),
            ["Missing/", "Z2", "Z10", "A.txt", "B.txt"])
        XCTAssertFalse(DetailPath.exclusion("A.txt", root: nil).exists)
        XCTAssertEqual(items.map(\.path), names)
    }

    func testAnchoredExclusionUsesSelectedRoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("cache"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertTrue(DetailPath.exclusion("/cache/", root: root).exists)
    }

    func testSizeAndRuleStatusShareTheSelectedTree() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        let source = root.appendingPathComponent("src")
        let cache = source.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1, 2, 3]).write(to: source.appendingPathComponent("keep"))
        try Data([4, 5]).write(to: cache.appendingPathComponent("nested"))
        try Data([6]).write(to: source.appendingPathComponent("ignored.log"))
        try Data([7]).write(to: source.appendingPathComponent("global"))
        let result = DetailScan.measure(
            [source, cache], root: root, patterns: ["missing.txt", "*.log", "cache/"],
            global: ["/src/global"])
        XCTAssertEqual(result.bytes, 3)
        XCTAssertEqual(result.exclusions.map(\.path), ["cache/", "*.log", "missing.txt"])
        XCTAssertEqual(result.exclusions.map(\.exists), [true, true, false])
    }

    func testXdgRulesStayInsideConfigRoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        let config = root.appendingPathComponent(".config")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = root.appendingPathComponent("settings")
        try Data([1, 2]).write(to: local)
        try Data([3]).write(to: config.appendingPathComponent("settings"))
        let result = DetailScan.measure(
            [local, config], root: root, patterns: [], xdgRoot: config, xdg: ["/settings"])
        XCTAssertEqual(result.bytes, 2)
        XCTAssertEqual(result.exclusions.map(\.exists), [true])
        XCTAssertEqual(result.exclusions.map(\.xdg), [true])
    }

    func testDisplayOrder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Z.folder"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent("LICENSE"))
        var rows = ["a.txt", "Z.folder", "LICENSE", "missing/", "b/cache", "*.log"].map {
            DetailPath.exclusion($0, root: root)
        }
        rows.append(DetailPath(MackeepPath(path: "z/A10", exists: true, isDir: true)))
        rows.append(DetailPath(MackeepPath(path: "A2", exists: true, isDir: true), xdg: true))
        let sorted = rows.sorted()
        XCTAssertTrue(sorted[0].xdg)
        XCTAssertEqual(
            sorted.map(\.path),
            ["A2", "z/A10", "Z.folder", "LICENSE", "b/cache", "missing/", "*.log", "a.txt"])
    }
}
