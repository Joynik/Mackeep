import SwiftUI

struct ProjectDetailView: View {
    @Environment(\.workspaceTheme) private var theme
    let project: MackeepProject
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void
    @State private var size: Int?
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
                    bytes: size, paths: project.files.count, exclusions: project.exclude.count)
                DetailActions(edit: onEdit, copy: onCopy, delete: onDelete)
                if paths.isEmpty && !project.files.isEmpty {
                    ProgressView()
                } else {
                    PathCard(files: paths)
                }
                ExclusionCard(
                    patterns: project.exclude, root: URL(fileURLWithPath: project.root, isDirectory: true))
            }.padding(26)
        }
        .task(id: [project.root] + project.files) { await estimateSize() }
    }

    private func estimateSize() async {
        size = nil
        paths = []
        let project = project
        let worker = Task.detached(priority: .utility) {
            let root = URL(fileURLWithPath: project.root, isDirectory: true)
            var urls = Set<URL>()
            var entries = [MackeepPath]()
            for path in project.files {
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
            ApplicationsModel.combinedSize(of: result.1)
        }
        let total = await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
        if !Task.isCancelled { size = total }
    }
}
