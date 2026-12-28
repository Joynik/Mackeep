import Foundation

/// The error of a call to Mackeep.
enum MackeepCommandError: LocalizedError {
    /// The tool cannot be run.
    case timedOut(path: String)
    case cannotRun(path: String, error: Error)

    /// The tool failed.
    case failed(path: String, code: Int32, message: String)

    /// The answer of the tool cannot be read.
    case invalidAnswer(path: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .timedOut(let path):
            L10n.string("error.queryTimeout", path)
        case .cannotRun(let path, let error):
            "Cannot run \(path): \(error.localizedDescription)"
        case .failed(let path, let code, let message):
            "\(path) failed with the code \(code): \(message)"
        case .invalidAnswer(let path, let message):
            "Cannot read the answer of \(path): \(message)"
        }
    }
}

/// The command line tool of Mackeep.
///
/// The tool is run with an explicit environment: the applications started
/// from the Finder do not inherit the environment of the shell.
struct MackeepCommand: Sendable {
    /// The path of the binary.
    let path: String

    /// The home directory of the user.
    let home: String

    /// The paths of the tools, given to the process.
    static let searchPaths: [String] = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
        "/usr/sbin",
        "/sbin"
    ]

    /// Create a command.
    ///
    /// - Parameters:
    ///   - path: The path of the binary.
    ///   - home: The home directory of the user.
    init(path: String, home: String = EditorPath.homeDirectory.path, xdgHome: String? = nil) {
        self.path = path
        self.home = home
        self.environment = [
            "HOME": home,
            "PATH": Self.searchPaths.joined(separator: ":"),
            "LANG": "en_US.UTF-8",
            "MACKEEP_FULL_DISK_ACCESS_HINT": L10n.string("error.fullDiskAccess.hint"),
            "XDG_CONFIG_HOME": xdgHome
                ?? (home == EditorPath.homeDirectory.path
                    ? EditorPath.xdgDirectory.path
                    : URL(fileURLWithPath: home).appendingPathComponent(".config").path)
        ]
    }

    /// The environment of the processes.
    ///
    /// It is explicit: the applications started from the Finder do not
    /// inherit the environment of the shell.
    var environment: [String: String]

    /// The token that can stop the command.
    var cancellation: CommandCancellation?
    var queryTimeout: TimeInterval = 20
    var input: Data?

    /// Run the tool and return what it writes on the standard output.
    ///
    /// - Parameter arguments: The arguments of the command.
    /// - Returns: The output of the command.
    func run(_ arguments: [String]) throws -> String {
        let result = try execute(arguments)
        try checkStatus(result)
        return try result.text(path: path)
    }

    /// Run the tool and decode its JSON answer.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the command.
    ///   - type: The type of the answer.
    /// - Returns: The answer of the command.
    func runJSON<T: Decodable>(_ arguments: [String], as type: T.Type) throws -> T {
        let result = try execute(arguments)
        try checkStatus(result)
        do {
            return try JSONDecoder().decode(CheckedResponse<T>.self, from: result.output).value
        } catch {
            throw MackeepCommandError.invalidAnswer(
                path: path,
                message: String(describing: error)
            )
        }
    }

    /// Run the tool and give its JSON events as they come.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the command.
    ///   - onEvent: The callback called for every event.
    func streamEvents(
        _ arguments: [String],
        allowEmpty: Bool = false,
        onEvent: @escaping (MackeepEvent) -> Void
    ) throws {
        var buffer = Data()
        var invalid: String?
        var approval: RemovalApproval?
        var progress = EventProgress()
        func consume(_ data: Data) {
            guard !data.isEmpty, invalid == nil else { return }
            do {
                let event = try JSONDecoder().decode(MackeepEvent.self, from: data)
                guard event.schemaVersion == MackeepSchema.version else {
                    throw MackeepCommandError.invalidAnswer(
                        path: path, message: "Unsupported event schema")
                }
                try progress.record(event, path: path)
                onEvent(event)
            } catch {
                struct Failure: Decodable { let error: MackeepError }
                let failure = try? JSONDecoder().decode(Failure.self, from: data).error
                if let failure, failure.code == "mass_removal" {
                    approval = RemovalApproval(failure)
                }
                invalid = failure?.message ?? error.localizedDescription
            }
        }
        let result = try execute(arguments) { chunk in
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 10) {
                consume(Data(buffer[..<newline]))
                buffer.removeSubrange(...newline)
            }
        }
        consume(buffer)
        if result.code != 0, let approval { throw approval }
        if result.code != 0, result.error.isEmpty, let invalid {
            throw MackeepCommandError.failed(path: path, code: result.code, message: invalid)
        }
        try checkStatus(result)
        if let invalid { throw MackeepCommandError.invalidAnswer(path: path, message: invalid) }
        guard progress.isSuccessful(allowEmpty: allowEmpty) else {
            throw MackeepCommandError.invalidAnswer(
                path: path, message: "Missing successful completion")
        }
    }

    /// The version of the tool.
    func version() -> String? {
        guard
            let output: String = try? run(["--version"]),
            let index: String.Index = output.firstIndex(of: " ")
        else {
            return nil
        }
        return String(
            output[output.index(after: index)...].trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The capabilities of the tool.
    ///
    /// The tool is asked what it can do, so an old version of Mackeep, that
    /// has no JSON and no exclusion rules, is detected.
    func capabilities() -> MackeepCapabilities {
        let config = try? runJSON(["--json", "config"], as: MackeepConfig.self)
        return MackeepCapabilities(
            version: config?.version ?? version() ?? "",
            supportsJSON: config != nil,
            supportsExclusions: config?.schemaVersion == MackeepSchema.version
        )
    }

    // MARK: - Private

    private func standardInput(_ temporary: UnsafeMutablePointer<FILE>?) throws -> FileHandle {
        guard let input else { return .nullDevice }
        guard let temporary else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: fileno(temporary), closeOnDealloc: false)
        try handle.write(contentsOf: input)
        try handle.seek(toOffset: 0)
        return handle
    }

    /// Run the tool and collect its output.
    /// Both pipes must be drained while the child is running.
    private func execute(
        _ arguments: [String],
        onOutput: ((Data) -> Void)? = nil
    ) throws -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = environment
        // A private, unlinked file avoids argv limits and pipe backpressure on large selections.
        let temporary = input == nil ? nil : tmpfile()
        defer { if let temporary { fclose(temporary) } }
        process.standardInput = try standardInput(temporary)
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do {
            if let cancellation { try cancellation.launch(process) } else { try process.run() }
        } catch is CancellationError { throw CancellationError() } catch {
            throw MackeepCommandError.cannotRun(path: path, error: error)
        }
        // Only read-only probes can be stopped immediately. Writes use cooperative cancellation.
        let query = [
            ["--version"], ["--json", "config"], ["--json", "list"],
            ["--json", "projects", "list"], ["--json", "projects", "list", "--catalog"]
        ].contains(arguments)
        let deadline = query ? QueryDeadline(process: process, seconds: queryTimeout) : nil
        defer { cancellation?.forget() }
        let diagnostics = PipeData()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            diagnostics.data = errors.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        var data = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if let onOutput { onOutput(chunk) } else { data.append(chunk) }
        }
        process.waitUntilExit()
        group.wait()
        if deadline?.finish() == true { throw MackeepCommandError.timedOut(path: path) }
        if cancellation?.isCancelled == true { throw CancellationError() }
        return CommandOutput(
            output: data,
            error: String(data: diagnostics.data, encoding: .utf8)
                ?? "Command diagnostics are not UTF-8.",
            code: process.terminationStatus)
    }

    private final class QueryDeadline: @unchecked Sendable {
        private let lock = NSLock()
        private var timedOut = false
        private var finished = false

        init(process: Process, seconds: TimeInterval) {
            let deadline = DispatchTime.now() + seconds
            DispatchQueue.global().asyncAfter(deadline: deadline) { [weak self, weak process] in
                guard let self, let process else { return }
                lock.withLock {
                    guard !self.finished, process.isRunning else { return }
                    self.timedOut = true
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }

        func finish() -> Bool {
            lock.withLock {
                finished = true
                return timedOut
            }
        }
    }

    private struct CommandOutput {
        let output: Data

        func text(path: String) throws -> String {
            guard let value = String(data: output, encoding: .utf8) else {
                throw MackeepCommandError.invalidAnswer(path: path, message: "Output is not UTF-8")
            }
            return value
        }
        let error: String
        let code: Int32
    }

    /// Read only after the dispatch group has synchronized the pipe reader.
    private final class PipeData: @unchecked Sendable { var data = Data() }

    private func checkStatus(_ result: CommandOutput) throws {
        if result.code != 0 {
            throw MackeepCommandError.failed(
                path: path, code: result.code,
                message: result.error.isEmpty ? try result.text(path: path) : result.error)
        }
    }

}

private struct CheckedResponse<Value: Decodable>: Decodable {
    let value: Value

    private enum Key: String, CodingKey { case version = "schema_version" }

    init(from decoder: Decoder) throws {
        if var items = try? decoder.unkeyedContainer() {
            while !items.isAtEnd { try Self.validate(items.superDecoder()) }
        } else {
            try Self.validate(decoder)
        }
        value = try Value(from: decoder)
    }

    private static func validate(_ decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Key.self)
        guard try fields.decode(Int.self, forKey: .version) == MackeepSchema.version else {
            throw DecodingError.dataCorruptedError(
                forKey: .version, in: fields, debugDescription: "Unsupported JSON schema")
        }
    }
}

/// The capabilities of the tool of Mackeep.
struct MackeepCapabilities: Equatable {
    /// The version of the tool.
    let version: String

    /// Whether the tool writes JSON.
    let supportsJSON: Bool

    /// Whether the tool knows the exclusion rules.
    let supportsExclusions: Bool

    /// Whether the tool is recent enough for the application.
    var isSupported: Bool { supportsJSON && supportsExclusions }
}

/// Track protocol completion independently from pipe buffering.
private struct EventProgress {
    private var active: Set<String> = []
    private var completed = 0
    private var sawError = false

    mutating func record(_ event: MackeepEvent, path: String) throws {
        switch event.event {
        case "start":
            guard let app = event.app, active.insert(app).inserted else {
                throw MackeepCommandError.invalidAnswer(
                    path: path, message: "Invalid application start")
            }
        case "done":
            guard let app = event.app, active.remove(app) != nil else {
                throw MackeepCommandError.invalidAnswer(
                    path: path, message: "Completion without start")
            }
            completed += 1
        case "error": sawError = true
        case "file", "skip": break
        default:
            throw MackeepCommandError.invalidAnswer(
                path: path, message: "Unknown event: \(event.event)")
        }
    }

    func isSuccessful(allowEmpty: Bool) -> Bool {
        active.isEmpty && !sawError && (completed > 0 || allowEmpty)
    }
}
