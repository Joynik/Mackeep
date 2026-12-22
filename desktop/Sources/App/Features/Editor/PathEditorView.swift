import SwiftUI

/// The list of the paths of an application.
struct PathEditorView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The title of the list.
    let title: String

    /// The paths.
    @Binding var paths: [EditorPath]

    /// Whether the paths are the XDG ones.
    let isXDG: Bool

    /// The callback called when a path is added.
    let onAdd: (String) -> Void

    /// The callback called when a path is removed.
    let onRemove: (EditorPath) -> Void

    /// The path that is written.
    @State private var newPath: String = ""

    var previewAvailable = true
    var sqliteExtensions: Set<String> = []

    private func scanFolder(_ path: EditorPath) -> Bool {
        guard !sqliteExtensions.isEmpty && !path.usesSQLite else { return false }
        return path.url.hasDirectoryPath
            || paths.contains {
                $0.usesSQLite && $0.path.hasPrefix(path.path + "/")
            }
    }

    private func offersSQLite(_ path: EditorPath) -> Bool {
        guard !sqliteExtensions.isEmpty else { return false }
        return path.usesSQLite
            || EditorPath.isSQLiteCandidate(path.url, extensions: sqliteExtensions)
    }

    private func isNested(_ path: EditorPath) -> Bool {
        path.usesSQLite
            && paths.contains {
                !$0.usesSQLite && path.path.hasPrefix($0.path + "/")
            }
    }

    private func pathText(_ path: String) -> some View {
        Text(path).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle).help(path)
    }

    private func sqliteToggle(_ path: EditorPath, nested: Bool) -> some View {
        Toggle(
            L10n.string("editor.sqlite"),
            isOn: Binding(
                get: { path.usesSQLite },
                set: { enabled in
                    var updated = paths
                    if let index = updated.firstIndex(where: { $0.id == path.id }) {
                        if nested && !enabled {
                            updated.remove(at: index)
                        } else {
                            updated[index].usesSQLite = enabled
                        }
                    } else if enabled {
                        var selected = path
                        selected.usesSQLite = true
                        updated.append(selected)
                    }
                    paths = updated
                })
        )
        .toggleStyle(.checkbox)
        .fixedSize()
        .help(L10n.string("editor.sqlite.help"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }

            if paths.isEmpty {
                Text(L10n.string("editor.paths.empty"))
                    .font(.caption)
                    .foregroundStyle(theme.muted)
            } else {
                ForEach(
                    EditorPath.displayOrder(
                        paths.filter { !isNested($0) }, previewAvailable: previewAvailable)
                ) { path in
                    HStack(spacing: 8) {
                        if offersSQLite(path) {
                            sqliteToggle(path, nested: false)
                        }
                        Image(
                            systemName: !previewAvailable
                                ? (path.path.hasSuffix("/") ? "folder" : "doc")
                                : path.exists
                                    ? (path.url.hasDirectoryPath ? "folder" : "doc")
                                    : DetailPath(
                                        MackeepPath(path: path.path, exists: false, isDir: false)
                                    ).icon
                        )
                        .foregroundStyle(
                            !previewAvailable || path.exists ? theme.muted : Color.orange)
                        pathText(path.path)
                        Spacer(minLength: 8)
                        Button {
                            onRemove(path)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.muted)
                        .help(L10n.string("editor.paths.remove"))
                    }
                    if scanFolder(path) {
                        SQLiteChildren(
                            folder: path, extensions: sqliteExtensions, paths: paths
                        ) { child in
                            HStack(spacing: 8) {
                                sqliteToggle(child, nested: true)
                                pathText(String(child.path.dropFirst(path.path.count + 1)))
                                Spacer()
                            }
                            .padding(.leading, 24)
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                FieldInfoLabel(
                    title: L10n.string("editor.paths.label"),
                    hint: L10n.string("editor.paths.placeholder"))
                HStack(spacing: 8) {
                    LeadingTextField(text: $newPath, monospaced: true, onSubmit: add)
                        .appFieldStyle()
                        .accessibilityLabel(L10n.string("editor.paths.label"))
                        .accessibilityIdentifier("paths.input")

                    Button(L10n.string("editor.paths.add")) {
                        add()
                    }
                    .buttonStyle(WorkspaceButton(primary: true))
                    .accessibilityIdentifier("paths.add")
                    .disabled(newPath.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    /// Add the path that is written.
    private func add() {
        let path: String = newPath.trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else { return }
        onAdd(path)
        newPath = ""
    }
}

private struct SQLiteChildren<Row: View>: View {
    let folder: EditorPath
    let extensions: Set<String>
    let paths: [EditorPath]
    let row: (EditorPath) -> Row
    @State private var matches: [String] = []

    private var children: [EditorPath] {
        let prefix = folder.path + "/"
        let selected = paths.filter { $0.usesSQLite && $0.path.hasPrefix(prefix) }
        let known = Set(paths.map(\.path))
        let found = matches.map { prefix + $0 }.filter { !known.contains($0) }
        let items = selected + found.map { EditorPath(path: $0, isXDG: folder.isXDG) }
        return EditorPath.displayOrder(
            items
                .filter { child in
                    !paths.contains { parent in
                        parent.path.hasPrefix(prefix) && child.path.hasPrefix(parent.path + "/")
                    }
                })
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(children) { child in row(child) }
        }
        .task(id: extensions) {
            let url = folder.url
            let types = extensions
            let scan = Task.detached(priority: .utility) {
                EditorPath.databases(in: url, extensions: types)
            }
            let result = await withTaskCancellationHandler {
                await scan.value
            } onCancel: {
                scan.cancel()
            }
            if !Task.isCancelled { matches = result }
        }
    }
}
