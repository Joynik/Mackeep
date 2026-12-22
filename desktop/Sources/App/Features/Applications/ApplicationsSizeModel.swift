import Foundation

/// Serialize directory scans, including those requested during rapid scrolling.
private actor SizeReader {
    static let shared = SizeReader()

    func measure(_ app: MackeepApplication, global: [String], globalXdg: [String]) -> DetailScan {
        var urls = Set<URL>()
        let home = EditorPath.homeDirectory.standardizedFileURL.path
        for (paths, xdg) in [(app.files, false), (app.xdgFiles, true)] {
            for path in paths where path.exists {
                if Task.isCancelled { return DetailScan() }
                let url = EditorPath.absoluteURL(of: path.path, isXDG: xdg).standardizedFileURL
                if url.path != "/" && url.path != home {
                    urls.insert(url)
                }
            }
        }
        return DetailScan.measure(
            urls, root: EditorPath.homeDirectory, patterns: app.exclude ?? [], global: global,
            xdgRoot: EditorPath.xdgDirectory, xdg: app.xdgExclude ?? [], globalXdg: globalXdg)
    }
}

extension ApplicationsModel {
    func estimateSize(for application: MackeepApplication) async {
        let generation = sizeGeneration
        guard scans[application.name] == nil else { return }
        if selection != application.name {
            do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
        }
        guard scans[application.name] == nil, !Task.isCancelled else { return }
        let scan = await SizeReader.shared.measure(
            application, global: config?.globalExclude ?? [],
            globalXdg: config?.document.values(inSection: "xdg_exclude") ?? [])
        if !Task.isCancelled, generation == sizeGeneration, scans[application.name] == nil {
            scans[application.name] = scan
        }
    }

    /// A database selected inside a folder already contributes to that folder's size.
    nonisolated static func combinedSize(
        of urls: Set<URL>, excluding: (URL, Bool) -> Bool = { _, _ in false }
    ) -> Int {
        let paths = Set(urls.map(\.path))
        var total = 0
        for url in urls {
            if Task.isCancelled { return 0 }
            var parent = url.deletingLastPathComponent()
            while parent.path != "/" && !paths.contains(parent.path) {
                parent.deleteLastPathComponent()
            }
            if parent.path == url.path || !paths.contains(parent.path) {
                total += size(of: url, excluding: excluding)
            }
        }
        return total
    }

    /// The size of a file or of a directory.
    ///
    /// - Parameter url: The path of the file.
    /// - Returns: The size in bytes.
    nonisolated static func size(
        of url: URL, excluding: (URL, Bool) -> Bool = { _, _ in false }
    ) -> Int {
        let manager: FileManager = .default
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey
        ]
        guard let info = try? url.resourceValues(forKeys: keys), info.isSymbolicLink != true else {
            return 0
        }
        if excluding(url, info.isDirectory == true) { return 0 }
        if info.isRegularFile == true { return info.fileSize ?? 0 }
        guard let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        else { return 0 }
        var bytes = 0
        for case let file as URL in enumerator {
            if Task.isCancelled { return 0 }
            guard let info = try? file.resourceValues(forKeys: keys), info.isSymbolicLink != true
            else { continue }
            if excluding(file, info.isDirectory == true) {
                if info.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            if info.isRegularFile == true { bytes += info.fileSize ?? 0 }
        }
        return bytes
    }
}

/// Collect matching rules during the size scan. Never enumerate unrelated home folders.
struct DetailScan: Sendable {
    var bytes = 0
    var exclusions: [DetailPath] = []

    static func measure(
        _ urls: Set<URL>, root: URL, patterns: [String], global: [String] = [],
        xdgRoot: URL? = nil, xdg: [String] = [], globalXdg: [String] = []
    ) -> Self {
        var home = RuleScope(root: root, patterns: patterns, global: global)
        var config = RuleScope(root: xdgRoot ?? root, patterns: xdg, global: globalXdg)
        let selected = Set(urls.map(\.standardizedFileURL))
        let bytes = ApplicationsModel.combinedSize(of: selected) { url, directory in
            guard !home.matcher.isEmpty || !config.matcher.isEmpty else { return false }
            // Directory enumerators can return /private/var for a selection under /var.
            let raw = url.path
            let path = raw.hasPrefix(home.prefix) ? raw : url.standardizedFileURL.path
            let excluded = home.excludes(path, directory)
            guard xdgRoot != nil, path.hasPrefix(config.prefix) else { return excluded }
            return config.excludes(path, directory) || excluded
        }
        guard !Task.isCancelled else { return Self() }
        return Self(bytes: bytes, exclusions: (home.rows() + config.rows(xdg: true)).sorted())
    }

    private struct RuleScope {
        let prefix: String
        let patterns: [String]
        let matcher: GlobMatcher
        var matches: [String: Bool] = [:]

        init(root: URL, patterns: [String], global: [String]) {
            let path = root.standardizedFileURL.path
            prefix = path == "/" ? path : path + "/"
            self.patterns = patterns
            matcher = GlobMatcher(patterns: global + patterns)
        }

        mutating func excludes(_ path: String, _ directory: Bool) -> Bool {
            guard !matcher.isEmpty else { return false }
            let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
            guard let rule = matcher.reason(for: relative, isDirectory: directory) else {
                return false
            }
            matches[rule] = directory || matches[rule] == true
            return true
        }

        func rows(xdg: Bool = false) -> [DetailPath] {
            patterns.map { pattern in
                DetailPath(
                    MackeepPath(
                        path: pattern, exists: matches[pattern] != nil,
                        isDir: matches[pattern] == true
                    ), xdg: xdg)
            }
        }
    }
}
