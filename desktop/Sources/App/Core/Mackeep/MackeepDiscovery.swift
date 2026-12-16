import Foundation

enum MackeepDiscovery {
    static let directories = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    static let bundledPath = Bundle.main.bundleURL
        .appendingPathComponent("Contents/Resources/mackeep-cli/mackeep-cli").path

    /// Only development builds can use an external tool.
    static func find() -> String? {
        #if DEBUG
            return find(bundled: bundledPath, fallback: directories)
        #else
            return find(bundled: bundledPath)
        #endif
    }

    static func find(bundled: String, fallback: [String] = []) -> String? {
        if isExecutable(bundled) { return bundled }
        for directory in fallback {
            for name in ["mackeep-cli", "mackeep"] {
                let path = directory + "/" + name
                if isExecutable(path) { return path }
            }
        }
        return nil
    }

    static func isExecutable(_ path: String, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return false
        }
        return !isDirectory.boolValue && fileManager.isExecutableFile(atPath: path)
    }
}

struct TerminalLink {
    let source: URL
    let directories: [URL]

    static var current: TerminalLink {
        let userBin = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin")
        return TerminalLink(
            source: URL(fileURLWithPath: MackeepDiscovery.bundledPath),
            directories: [userBin] + MackeepDiscovery.directories.map { URL(fileURLWithPath: $0) })
    }

    var existing: URL? {
        directories.map { $0.appendingPathComponent("mackeep-cli") }.first {
            FileManager.default.fileExists(atPath: $0.path)
                || (try? FileManager.default.destinationOfSymbolicLink(atPath: $0.path)) != nil
        }
    }

    func install() throws -> URL {
        guard let bin = directories.first, MackeepDiscovery.isExecutable(source.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        if let existing { return existing }
        let link = bin.appendingPathComponent("mackeep-cli")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        return link
    }
}
