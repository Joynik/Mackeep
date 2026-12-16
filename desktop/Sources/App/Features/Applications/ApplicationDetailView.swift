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
                ExclusionCard(patterns: patterns)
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
                    rows(files, external: false)
                    rows(xdg, external: true)
                }
            }
        }
    }
    private func rows(_ paths: [MackeepPath], external: Bool) -> some View {
        ForEach(Array(paths.enumerated()), id: \.offset) { index, file in
            if index > 0 || (external && !files.isEmpty) { Divider() }
            HStack(spacing: 12) {
                Image(
                    systemName: file.exists
                        ? (file.isDir ? "folder.fill" : "doc.text") : "questionmark.folder"
                )
                .foregroundStyle(file.exists ? theme.link : Color.orange).frame(width: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text((file.path as NSString).lastPathComponent).font(.body.weight(.medium))
                    if file.path.contains("/") {
                        Text(file.path).font(.caption.monospaced()).foregroundStyle(theme.muted)
                    }
                }.lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(file.path)
                Spacer(minLength: 0)
                if external { Text(".config").font(.caption).foregroundStyle(theme.muted) }
            }.padding(.horizontal, 14).padding(.vertical, 11)
        }
    }
}

struct ExclusionCard: View {
    @Environment(\.workspaceTheme) private var theme
    let patterns: [String]
    var body: some View {
        CardView(title: L10n.string("applications.exclusions.title")) {
            VStack(alignment: .leading, spacing: 7) {
                if patterns.isEmpty {
                    Text(L10n.string("applications.exclusions.empty")).foregroundStyle(
                        theme.muted)
                }
                ForEach(Array(patterns.enumerated()), id: \.offset) { _, pattern in
                    Text(pattern).font(.callout.monospaced()).textSelection(.enabled)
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
