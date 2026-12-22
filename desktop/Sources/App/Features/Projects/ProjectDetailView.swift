import SwiftUI

struct ProjectDetailView: View {
    @Environment(\.workspaceTheme) private var theme
    let project: MackeepProject
    let templates: [ProjectTemplate]
    private var files: [String] { project.effectiveFiles ?? project.files }
    private var exclude: [String] { project.effectiveExclude ?? project.exclude }
    private var sources: [String: [String]] {
        var names: [String: [String]] = [:]
        for rule in templates where rule.enabled && project.templates?.contains(rule.id) == true {
            for file in rule.files { names[file, default: []].append(rule.name) }
        }
        return names
    }
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void
    @State private var scan: DetailScan?
    @State private var paths: [MackeepPath] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                HStack(spacing: 16) {
                    Image(systemName: "folder.fill").font(.system(size: 48)).foregroundStyle(
                        theme.link)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(project.name).font(.title.weight(.semibold))
                        Text(project.root).font(.callout.monospaced()).foregroundStyle(
                            theme.muted
                        )
                        .textSelection(.enabled)
                    }
                }
                DetailMetrics(
                    bytes: scan?.bytes, paths: files.count,
                    exclusions: exclude.count)
                DetailActions(edit: onEdit, copy: onCopy, delete: onDelete)
                if paths.isEmpty && !files.isEmpty {
                    ProgressView()
                } else {
                    PathCard(files: paths, sources: sources)
                }
                ExclusionCard(rows: scan?.exclusions, empty: exclude.isEmpty)
            }.padding(26)
        }
        .task(id: [[project.root], files, exclude]) { await estimateSize() }
    }

    private func estimateSize() async {
        scan = nil
        paths = []
        let project = project
        let files = files
        let exclude = exclude
        let worker = Task.detached(priority: .utility) {
            let root = URL(fileURLWithPath: project.root, isDirectory: true)
            var urls = Set<URL>()
            var entries = [MackeepPath]()
            for path in files {
                if Task.isCancelled { break }
                let url = root.appendingPathComponent(path).standardizedFileURL
                var directory: ObjCBool = false
                let exists = FileManager.default.fileExists(
                    atPath: url.path, isDirectory: &directory)
                entries.append(MackeepPath(path: path, exists: exists, isDir: directory.boolValue))
                if exists { urls.insert(url) }
            }
            return (entries, urls)
        }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled else { return }
        paths = result.0
        let scan = Task.detached(priority: .utility) {
            DetailScan.measure(
                result.1, root: URL(fileURLWithPath: project.root, isDirectory: true),
                patterns: exclude)
        }
        let total = await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
        if !Task.isCancelled { self.scan = total }
    }
}
