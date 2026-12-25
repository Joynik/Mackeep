import XCTest

@testable import MackeepDesktop

@MainActor
extension BackupModelTests {
    func testMassRemovalIsNotLoggedAsASuccess() async throws {
        let command = try makeTool()
        let token = String(repeating: "a", count: 64)
        let script = """
            #!/bin/sh
            if [ "$2" = config ]; then cat "$CONFIG"; exit; fi
            echo '{"schema_version":4,"error":{"code":"mass_removal",\
            "message":"Review changes","count":15,"total":20,"token":"\(token)"}}'
            exit 1
            """
        try script.write(toFile: command.path, atomically: false, encoding: .utf8)
        let model = BackupModel(
            command: command,
            historyStore: HistoryStore(url: directory.appendingPathComponent("history.json")))
        model.backup()
        try await waitForThePlan(model)
        XCTAssertNil(model.lastRun)
        XCTAssertEqual(model.removalApproval?.count, 15)
        XCTAssertEqual(model.removalApproval?.total, 20)
        XCTAssertEqual(model.removalApproval?.token, token)
    }

    func testArchiveNameSurvivesRestoreConfirmation() async throws {
        let command = try makeTool()
        let config = directory.appendingPathComponent("config.json")
        var data = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any])
        data["versions_enabled"] = true
        data["cloud_archives"] = true
        data["archives"] = ["new.tar.gz", "old.tar.gz"]
        try JSONSerialization.data(withJSONObject: data).write(to: config)
        let script = """
            #!/bin/sh
            echo "$*" >> "$HOME/arguments"
            case "$2" in
              config) cat "$CONFIG";;
              versions) exit 0;;
              restore)
                if [ "$3" = --dry-run ]; then cat "$PLAN"; exit; fi
                echo '{"schema_version":4,"event":"start","app":"demo"}'
                echo '{"schema_version":4,"event":"done","app":"demo"}';;
            esac
            """
        try script.write(toFile: command.path, atomically: false, encoding: .utf8)
        let model = BackupModel(
            command: command,
            historyStore: HistoryStore(url: directory.appendingPathComponent("history.json")))
        model.dryRunRestore(archive: "old.tar.gz")
        try await waitForThePlan(model)
        model.restore()
        try await waitForThePlan(model)
        let args = try String(
            contentsOf: directory.appendingPathComponent("arguments"), encoding: .utf8)
        XCTAssertTrue(args.contains("versions prepare old.tar.gz"))
        XCTAssertTrue(args.contains("restore --force --archive=old.tar.gz"))
        XCTAssertEqual(model.lastRun?.succeeded, true)
    }

    func testSharedExclusionCases() throws {
        struct Sample: Decodable {
            let rules: [String]
            let path: String
            let directory: Bool
            let excluded: Bool
        }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../tests/matcher_cases.json").standardizedFileURL
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: url))
        for sample in samples {
            XCTAssertEqual(
                GlobMatcher(patterns: sample.rules).matches(
                    sample.path, isDirectory: sample.directory), sample.excluded, sample.path)
        }
    }
}
