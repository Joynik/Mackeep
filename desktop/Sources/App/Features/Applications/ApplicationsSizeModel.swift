import Foundation

/// Serialize directory scans, including those requested during rapid scrolling.
private actor SizeReader {
    static let shared = SizeReader()

    func measure(_ app: MackeepApplication) -> Int {
        var urls = Set<URL>()
        let home = EditorPath.homeDirectory.standardizedFileURL.path
        for (paths, xdg) in [(app.files, false), (app.xdgFiles, true)] {
            for path in paths where path.exists {
                if Task.isCancelled { return 0 }
                let url = EditorPath.absoluteURL(of: path.path, isXDG: xdg).standardizedFileURL
                if url.path != "/" && url.path != home {
                    urls.insert(url)
                }
            }
        }
        return ApplicationsModel.combinedSize(of: urls)
    }
}

extension ApplicationsModel {
    func estimateSize(for application: MackeepApplication) async {
        let generation = sizeGeneration
        guard sizes[application.name] == nil else { return }
        if selection != application.name {
            do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
        }
        guard sizes[application.name] == nil, !Task.isCancelled else { return }
        let bytes = await SizeReader.shared.measure(application)
        if !Task.isCancelled, generation == sizeGeneration, sizes[application.name] == nil {
            sizes[application.name] = bytes
        }
    }

    /// A database selected inside a folder already contributes to that folder's size.
    nonisolated static func combinedSize(of urls: Set<URL>) -> Int {
        let paths = Set(urls.map(\.path))
        var total = 0
        for url in urls {
            if Task.isCancelled { return 0 }
            var parent = url.deletingLastPathComponent()
            while parent.path != "/" && !paths.contains(parent.path) {
                parent.deleteLastPathComponent()
            }
            if parent.path == url.path || !paths.contains(parent.path) {
                total += size(of: url)
            }
        }
        return total
    }

    /// The size of a file or of a directory.
    ///
    /// - Parameter url: The path of the file.
    /// - Returns: The size in bytes.
    nonisolated static func size(of url: URL) -> Int {
        let manager: FileManager = .default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]
        guard let info = try? url.resourceValues(forKeys: keys), info.isSymbolicLink != true else {
            return 0
        }
        if info.isRegularFile == true { return info.fileSize ?? 0 }
        guard let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        else { return 0 }
        var bytes = 0
        for case let file as URL in enumerator {
            if Task.isCancelled { return 0 }
            guard let info = try? file.resourceValues(forKeys: keys), info.isRegularFile == true,
                info.isSymbolicLink != true
            else { continue }
            bytes += info.fileSize ?? 0
        }
        return bytes
    }
}
