import SwiftUI

struct ApplicationDetailView: View {
    @Environment(\.workspaceTheme) private var theme
    let application: MackeepApplication
    let model: ApplicationsModel
    @Environment(\.openWindow) private var openWindow
    @State private var showsDeletion = false

    var body: some View {
        let patterns = (application.exclude ?? []) + (application.xdgExclude ?? [])
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                HStack(spacing: 14) {
                    AppBadge(name: application.displayName, size: 68)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(application.displayName).font(.title.weight(.semibold)).textSelection(
                            .enabled)
                        Text(application.name).font(.callout.monospaced()).foregroundStyle(
                            .secondary)
                        Text(
                            L10n.string(
                                application.isCustom
                                    ? "applications.source.custom" : "applications.source.builtin")
                        )
                        .font(.caption).foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Toggle(
                        L10n.string("applications.sync.label", application.displayName),
                        isOn: Binding(
                            get: { model.isEnabled(application) },
                            set: { model.setEnabled($0, for: application) })
                    )
                    .labelsHidden().toggleStyle(.switch)
                }
                if let error = application.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                DetailMetrics(
                    bytes: model.sizes[application.name],
                    paths: application.files.count + application.xdgFiles.count,
                    exclusions: patterns.count)
                DetailActions(
                    edit: application.isCustom ? { openWindow(value: application.name) } : nil,
                    copy: { model.copyRequest = application },
                    delete: {
                        if application.isCustom {
                            showsDeletion = true
                        } else {
                            model.delete(application)
                        }
                    })
                PathCard(files: application.files, xdg: application.xdgFiles)
                ExclusionCard(
                    patterns: application.exclude ?? [], root: EditorPath.homeDirectory,
                    xdg: application.xdgExclude ?? [])
            }.padding(26)
        }
        .task(id: model.sizeGeneration) { await model.estimateSize(for: application) }
        .confirmationDialog(
            L10n.string("applications.delete.confirm", application.displayName),
            isPresented: $showsDeletion, titleVisibility: .visible
        ) {
            Button(L10n.string("applications.delete"), role: .destructive) {
                model.delete(application)
            }
            Button(L10n.string("editor.create.cancel"), role: .cancel) { showsDeletion = false }
        }
    }
}

struct DetailActions: View {
    let edit: (() -> Void)?
    let copy: () -> Void
    let delete: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }.fixedSize()
            VStack(alignment: .leading, spacing: 8) { buttons }
        }.buttonStyle(WorkspaceButton()).appControlSize()
    }
    @ViewBuilder private var buttons: some View {
        if let edit {
            Button(action: edit) { Label(L10n.string("applications.edit"), systemImage: "pencil") }
        }
        Button(action: copy) {
            Label(L10n.string("applications.duplicate"), systemImage: "doc.on.doc")
        }
        Button(role: .destructive, action: delete) {
            Label(L10n.string("applications.delete"), systemImage: "trash")
        }
    }
}

struct DetailPath: Comparable {
    let path: String
    let exists: Bool
    let directory: Bool
    let xdg: Bool
    let name: String

    init(_ file: MackeepPath, xdg: Bool = false) {
        path = file.path
        exists = file.exists
        self.xdg = xdg
        name = (path as NSString).lastPathComponent
        // Missing entries have no filesystem type. Use the spelling as a display hint.
        directory = file.isDir || (!exists && (path.hasSuffix("/") ||
            ((name as NSString).pathExtension.isEmpty && !name.contains("*"))))
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.exists != rhs.exists { return lhs.exists }
        if lhs.directory != rhs.directory { return lhs.directory }
        let order = lhs.name.localizedStandardCompare(rhs.name)
        if order != .orderedSame { return order == .orderedAscending }
        if lhs.path != rhs.path { return lhs.path < rhs.path }
        return !lhs.xdg && rhs.xdg
    }

    static func exclusion(_ pattern: String, root: URL) -> Self {
        let relative = pattern.hasPrefix("!") ? String(pattern.dropFirst()) : pattern
        let url = URL(fileURLWithPath: relative, relativeTo: root)
        var directory: ObjCBool = false
        let exists = !relative.isEmpty && !relative.contains(where: { "*?[".contains($0) })
            && FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
        return Self(MackeepPath(path: pattern, exists: exists, isDir: directory.boolValue))
    }
}

struct PathCard: View {
    @Environment(\.workspaceTheme) private var theme
    let files: [MackeepPath]
    var xdg: [MackeepPath] = []
    var body: some View {
        CardView(title: L10n.string("applications.paths.title")) {
            if files.isEmpty && xdg.isEmpty {
                Text(L10n.string("applications.paths.empty")).foregroundStyle(theme.muted)
                    .padding(
                        14)
            } else {
                VStack(spacing: 0) {
                    rows((files.map { DetailPath($0) } + xdg.map { DetailPath($0, xdg: true) }).sorted())
                }
            }
        }
    }
    private func rows(_ paths: [DetailPath]) -> some View {
        ForEach(Array(paths.enumerated()), id: \.offset) { index, file in
            if index > 0 { Divider() }
            HStack(spacing: 12) {
                Image(
                    systemName: file.exists
                        ? (file.directory ? "folder.fill" : "doc.text") : "questionmark.folder"
                )
                .foregroundStyle(file.exists ? theme.link : Color.orange).frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.name).font(.body.weight(.medium))
                    if file.path.contains("/") {
                        Text(file.path).font(.caption.monospaced()).foregroundStyle(theme.muted)
                    }
                }.lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(file.path)
                Spacer(minLength: 0)
                if file.xdg { Text(".config").font(.caption).foregroundStyle(theme.muted) }
            }.padding(.horizontal, 14).padding(.vertical, 11)
        }
    }
}

struct ExclusionCard: View {
    @Environment(\.workspaceTheme) private var theme
    let patterns: [String]
    let root: URL
    var xdg: [String] = []
    @State private var ordered: [String] = []

    var body: some View {
        CardView(title: L10n.string("applications.exclusions.title")) {
            VStack(alignment: .leading, spacing: 7) {
                if patterns.isEmpty && xdg.isEmpty {
                    Text(L10n.string("applications.exclusions.empty")).foregroundStyle(
                        theme.muted)
                }
                ForEach(Array(ordered.enumerated()), id: \.offset) { _, pattern in
                    Text(pattern).font(.callout.monospaced()).textSelection(.enabled)
                }
            }.padding(14)
        }
        .task(id: [[root.path], patterns, xdg]) {
            ordered = []
            let xdgRoot = EditorPath.xdgDirectory
            let worker = Task.detached(priority: .utility) { [patterns, root, xdg] in
                let home = patterns.map { DetailPath.exclusion($0, root: root) }
                let config = xdg.map { DetailPath.exclusion($0, root: xdgRoot) }
                return (home + config).sorted().map(\.path)
            }
            let result = await worker.value
            if !Task.isCancelled { ordered = result }
        }
    }
}

struct CardView<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.headline)
            content.frame(maxWidth: .infinity, alignment: .leading)
                .workspaceSurface()
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
        }
    }
}
