import SwiftUI

/// The catalog, selection and conflict choices belong to this sheet alone.
struct RestoreWizard: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceTheme) private var theme
    @Bindable var model: BackupModel
    let start: RestoreStart

    private enum Step { case files, options, review }
    @State private var configured = false
    @State private var step = Step.files
    @State private var draft = RestoreDraft()
    @State private var unavailable: [String] = []
    @State private var archive: String?
    @State private var loading = true

    private var busy: Bool { model.isRunning || loading }
    private var conflicts: [MackeepAction] {
        model.plan?.actions.filter { $0.action == "conflict" } ?? []
    }

    var body: some View {
        if configured {
            RestoreConfirmationView(model: model, initialArchive: model.archive)
        } else {
            wizard.onDisappear { if !configured && model.isPreview { model.cancel() } }
        }
    }

    private var wizard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.string("backup.restore.title")).font(.title3.weight(.semibold))
                Spacer()
                if step == .files {
                    ArchivePicker(
                        names: model.archiveNames,
                        selection: Binding(
                            get: { archive ?? model.archive ?? "current" }, set: { archive = $0 }
                        )
                    ).disabled(busy)
                } else if let archive = model.archive {
                    Text(archive == "current" ? L10n.string("versions.current") : archive)
                        .font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if busy {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch step {
                    case .files:
                        RestoreFileList(draft: $draft, unavailable: unavailable)
                    case .options:
                        options
                    case .review:
                        review
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                let bytes = draft.selected.reduce(0) { $0 + (draft.tree.sizes[$1] ?? 0) }
                Text(L10n.string("restore.selected", draft.selected.count, restoreSize(bytes)))
                    .monospacedDigit().foregroundStyle(theme.muted)
                Spacer()
                if step == .files && start.owner == nil && draft.selected.isEmpty {
                    Button(L10n.string("restore.configured")) { configured = true }
                        .disabled(busy)
                        .accessibilityIdentifier("restore.configured")
                }
                Button(L10n.string("backup.restore.cancel"), role: .cancel) { dismiss() }
                    .disabled(model.isRunning && !model.canCancel)
                if step != .files {
                    Button(L10n.string("onboarding.back")) {
                        draft.decisions = [:]
                        step = step == .review ? .options : .files
                    }.disabled(busy)
                }
                nextButton
                    .buttonStyle(WorkspaceButton(primary: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy)
            }
        }
        .padding(AppControl.formInset)
        .frame(width: 780, height: 580)
        .workspaceCanvas()
        .appControlSize()
        .buttonStyle(WorkspaceButton())
        .appError($model.presentedError)
        .task(id: archive) { await load() }
        .onChange(of: model.isPreview) { _, preview in if !preview { dismiss() } }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        draft.load(RestoreTree(items: []), owner: start.owner)
        unavailable = []
        do {
            let catalog = try await model.restoreCatalog(archive: archive)
            let tree = await Task.detached(priority: .userInitiated) {
                RestoreTree(items: catalog.items)
            }.value
            try Task.checkCancellation()
            draft.load(tree, owner: start.owner)
            unavailable = catalog.unavailable
            if let owner = start.owner, draft.selected.isEmpty, !unavailable.contains(owner) {
                unavailable.insert(owner, at: 0)
            }
        } catch is CancellationError {
        } catch { model.present(error) }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker(L10n.string("backup.restore.destination"), selection: $draft.alternate) {
                Text(L10n.string("restore.original")).tag(false)
                Text(L10n.string("restore.other")).tag(true)
            }.pickerStyle(.radioGroup)
            if draft.alternate {
                FolderField(
                    path: $draft.folder, title: L10n.string("restore.other"),
                    choose: L10n.string("settings.storage.choose"))
            }
            Divider()
            Picker(L10n.string("restore.policy"), selection: $draft.policy) {
                Text(L10n.string("backup.restore.replace")).tag(RestoreRequest.Policy.replace)
                Text(L10n.string("restore.missing")).tag(RestoreRequest.Policy.missing)
                Text(L10n.string("restore.ask")).tag(RestoreRequest.Policy.ask)
            }.pickerStyle(.radioGroup)
            Label(L10n.string("restore.keep"), systemImage: "info.circle").foregroundStyle(
                theme.muted)
        }.padding(.vertical)
    }

    @ViewBuilder private var review: some View {
        if let plan = model.plan {
            if !conflicts.isEmpty {
                Text(L10n.string("restore.ask")).font(.headline)
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(conflicts) { row in
                            HStack {
                                Text(verbatim: row.dst).font(.callout.monospaced())
                                    .textSelection(.enabled).frame(
                                        maxWidth: .infinity, alignment: .leading)
                                ForEach([true, false], id: \.self) { replace in
                                    Button(
                                        L10n.string(
                                            replace ? "backup.restore.replace" : "restore.skip")
                                    ) {
                                        draft.decisions[row.dst] = replace
                                    }.buttonStyle(
                                        WorkspaceButton(
                                            primary: draft.decisions[row.dst] == replace))
                                }
                            }
                            Divider()
                        }
                    }.padding()
                }.workspaceSurface()
            } else {
                if let totals = model.restoreTotals(for: plan.actions) {
                    HStack {
                        Text(
                            L10n.string(
                                "backup.restore.counts", totals.new, totals.replace, totals.skip)
                        )
                        .monospacedDigit()
                        Spacer()
                        Text(restoreSize(plan.summary.totalBytes)).monospacedDigit()
                    }
                    if totals.replace > 0 {
                        Label(
                            L10n.string("backup.restore.warning"),
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(theme.warning)
                    }
                }
                PlanTableView(
                    actions: plan.actions, showsDestination: true,
                    willOverwrite: model.willOverwrite)
            }
        } else {
            ContentUnavailableView(
                L10n.string("backup.empty.title"), systemImage: "doc.text.magnifyingglass")
        }
    }

    @ViewBuilder private var nextButton: some View {
        switch step {
        case .files:
            Button(L10n.string("onboarding.next")) { step = .options }
                .disabled(draft.selected.isEmpty)
                .accessibilityIdentifier("restore.options")
        case .review where model.plan != nil && conflicts.isEmpty:
            Button(L10n.string("backup.restore.confirm")) { model.restore() }
                .disabled(
                    model.plannedSelection != draft.request || (model.summary?.files ?? 0) == 0
                )
                .accessibilityIdentifier("backup.restore.confirm")
        default:
            Button(L10n.string("restore.preview")) {
                step = .review
                model.dryRunRestore(archive: model.archive, selection: draft.request)
            }
            .disabled(
                draft.alternate && draft.folder.isEmpty
                    || step == .review && conflicts.contains { draft.decisions[$0.dst] == nil }
            )
            .accessibilityIdentifier("restore.preview")
        }
    }
}

private func restoreSize(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
}

private struct RestoreFileList: View {
    @Environment(\.workspaceTheme) private var theme
    @Binding var draft: RestoreDraft
    let unavailable: [String]

    var body: some View {
        let roots = draft.visible
        let leaves = Set(roots.flatMap(\.leaves))
        HStack {
            Picker(L10n.string("restore.select"), selection: $draft.category) {
                Text(L10n.string("backup.filter.all")).tag(RestoreDraft.Category.all)
                Text(L10n.string("section.applications.title")).tag(
                    RestoreDraft.Category.applications)
                Text(L10n.string("section.projects.title")).tag(RestoreDraft.Category.projects)
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            TextField(L10n.string("editor.search.button"), text: $draft.query).textFieldStyle(
                .roundedBorder)
            checkbox(leaves, title: L10n.string("restore.all"))
                .disabled(leaves.isEmpty).accessibilityIdentifier("restore.all")
        }
        if !unavailable.isEmpty {
            Label(
                L10n.string("restore.unavailable", unavailable.joined(separator: ", ")),
                systemImage: "info.circle"
            )
            .font(.caption).foregroundStyle(theme.warning).lineLimit(2).help(
                unavailable.joined(separator: "\n"))
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                rows(roots)
            }.padding(.horizontal, 12)
        }
        .workspaceSurface()
        .overlay {
            if roots.isEmpty {
                ContentUnavailableView(
                    L10n.string("backup.empty.title"), systemImage: "doc.text.magnifyingglass")
            }
        }
    }

    private func rows(_ nodes: [RestoreTree.Node]) -> some View {
        ForEach(draft.rows(nodes), id: \.node.id) { entry in
            let node = entry.node
            let depth = entry.depth
            let open = !draft.query.isEmpty || draft.expanded.contains(node.id)
            HStack(spacing: 8) {
                if !node.children.isEmpty {
                    Button {
                        if open {
                            draft.expanded.remove(node.id)
                        } else {
                            draft.expanded.insert(node.id)
                        }
                    } label: {
                        Image(systemName: open ? "chevron.down" : "chevron.right")
                            .frame(width: 16, height: 22).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!draft.query.isEmpty)
                        .accessibilityLabel(node.title)
                } else {
                    Color.clear.frame(width: 16, height: 1)
                }
                checkbox(node.leaves, title: node.title, symbol: icon(node, depth: depth))
                    .help(node.id.path.isEmpty ? node.id.owner : node.id.path)
                if depth == 0 {
                    Text(verbatim: node.id.owner).font(.caption.monospaced()).foregroundStyle(
                        theme.muted
                    )
                    .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Text(restoreSize(node.bytes)).monospacedDigit().foregroundStyle(theme.muted)
            }.padding(.leading, CGFloat(depth) * 18).frame(minHeight: 34)
            Divider()
        }
    }

    private func icon(_ node: RestoreTree.Node, depth: Int) -> String {
        if depth == 0 {
            return node.id.owner.hasPrefix("project:") ? "folder.badge.gearshape" : "app"
        }
        return node.folder ? "folder" : "doc"
    }

    private func checkbox(
        _ leaves: Set<RestoreTree.Key>, title: String, symbol: String? = nil
    ) -> some View {
        let checked = !leaves.isEmpty && leaves.isSubset(of: draft.selected)
        let partial = !checked && !draft.selected.isDisjoint(with: leaves)
        return Button {
            draft.toggle(leaves)
        } label: {
            HStack {
                Image(
                    systemName: checked
                        ? "checkmark.square.fill" : partial ? "minus.square.fill" : "square"
                )
                .foregroundStyle(checked || partial ? theme.accent : theme.muted)
                if let symbol { Image(systemName: symbol).foregroundStyle(theme.link) }
                Text(verbatim: title).lineLimit(1).truncationMode(.middle)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(checked ? .isSelected : [])
    }
}
