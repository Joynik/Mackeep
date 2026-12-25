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
                            theme.muted)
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
                    .labelsHidden().appSwitchSize()
                }
                if let error = application.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(
                        theme.destructive)
                }
                DetailMetrics(
                    bytes: model.scans[application.name]?.bytes,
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
                    rows: model.scans[application.name]?.exclusions, empty: patterns.isEmpty)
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

struct DetailPath: Comparable, Sendable {
    let path: String
    let exists: Bool
    let directory: Bool
    let xdg: Bool
    let name: String

    var icon: String {
        if directory { return exists ? "folder.fill" : "questionmark.folder" }
        return exists ? "doc.text" : "doc"
    }

    init(_ file: MackeepPath, xdg: Bool = false) {
        path = file.path
        exists = file.exists
        self.xdg = xdg
        name = (path as NSString).lastPathComponent
        // Missing entries have no filesystem type. Use the spelling as a display hint.
        directory =
            file.isDir
            || (!exists
                && (path.hasSuffix("/")
                    || ((name as NSString).pathExtension.isEmpty && !name.contains("*"))))
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.exists != rhs.exists { return lhs.exists }
        if lhs.directory != rhs.directory { return lhs.directory }
        let order = lhs.name.localizedStandardCompare(rhs.name)
        if order != .orderedSame { return order == .orderedAscending }
        if lhs.path != rhs.path { return lhs.path < rhs.path }
        return !lhs.xdg && rhs.xdg
    }

    static func exclusion(_ pattern: String, root: URL?) -> Self {
        guard let root else {
            return Self(MackeepPath(path: pattern, exists: false, isDir: false))
        }
        let relative = pattern.hasPrefix("!") ? String(pattern.dropFirst()) : pattern
        let url = root.appendingPathComponent(String(relative.drop(while: { $0 == "/" })))
        var directory: ObjCBool = false
        let exists =
            !relative.isEmpty && !relative.split(separator: "/").contains("..")
            && !relative.contains(where: { "*?".contains($0) })
            && FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
        return Self(
            MackeepPath(
                path: pattern, exists: exists && (!pattern.hasSuffix("/") || directory.boolValue),
                isDir: directory.boolValue))
    }
}

struct PathCard: View {
    @Environment(\.workspaceTheme) private var theme
    let files: [MackeepPath]
    var xdg: [MackeepPath] = []
    var sources: [String: [String]] = [:]
    var body: some View {
        CardView(title: L10n.string("applications.paths.title")) {
            if files.isEmpty && xdg.isEmpty {
                Text(L10n.string("applications.paths.empty")).foregroundStyle(theme.muted)
                    .padding(
                        14)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    rows(
                        (files.map { DetailPath($0) } + xdg.map { DetailPath($0, xdg: true) })
                            .sorted())
                }
            }
        }
    }
    private func rows(_ paths: [DetailPath]) -> some View {
        ForEach(Array(paths.enumerated()), id: \.offset) { index, file in
            if !file.exists && (index == 0 || paths[index - 1].exists) {
                Text(L10n.string("backup.filter.missing")).font(.caption.bold())
                    .foregroundStyle(theme.warning).padding(.horizontal, 14).padding(.top, 10)
            } else if index > 0 {
                Divider()
            }
            HStack(spacing: 12) {
                Image(systemName: file.icon)
                    .foregroundStyle(file.exists ? theme.link : theme.warning).frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.name).font(.body.weight(.medium))
                    if file.path.contains("/") {
                        Text(file.path).font(.caption.monospaced()).foregroundStyle(theme.muted)
                    }
                }.lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(file.path)
                Spacer(minLength: 0)
                if let names = sources[file.path] {
                    Text(names.joined(separator: ", ")).font(.caption).foregroundStyle(theme.muted)
                        .lineLimit(1).help(names.joined(separator: ", "))
                }
                if file.xdg { Text(".config").font(.caption).foregroundStyle(theme.muted) }
            }.padding(.horizontal, 14).padding(.vertical, 11)
        }
    }
}

struct ExclusionCard: View {
    @Environment(\.workspaceTheme) private var theme
    let rows: [DetailPath]?
    let empty: Bool

    var body: some View {
        CardView(title: L10n.string("applications.exclusions.title")) {
            LazyVStack(alignment: .leading, spacing: 9) {
                if empty {
                    Text(L10n.string("applications.exclusions.empty")).foregroundStyle(theme.muted)
                } else if let rows {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        if !row.exists && (index == 0 || rows[index - 1].exists) {
                            Text(L10n.string("details.unmatched")).font(.caption.bold())
                                .foregroundStyle(theme.muted)
                        }
                        HStack(spacing: 10) {
                            let mask = row.path.contains("*") || row.path.contains("?")
                            Image(systemName: mask ? "asterisk" : row.directory ? "folder" : "doc")
                                .frame(width: 18).foregroundStyle(
                                    row.exists ? theme.link : theme.muted)
                            Text(verbatim: row.path).font(.callout.monospaced()).textSelection(
                                .enabled)
                            if row.xdg {
                                Text(".config").font(.caption).foregroundStyle(theme.muted)
                            }
                        }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }.padding(14)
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
