import SwiftUI

/// The table of the actions of a plan.
struct PlanTableView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The actions.
    let actions: [MackeepAction]
    var isPreview = true
    var showsDestination = false
    var willOverwrite: (MackeepAction) -> Bool = { _ in false }

    var body: some View {
        Table(actions) {
            TableColumn(L10n.string("backup.table.application")) { action in
                Text(action.app)
                    .font(.callout.monospaced())
            }
            TableColumn(L10n.string("backup.table.action")) { action in
                let status = ActionPresentation(
                    action, preview: isPreview, restore: showsDestination,
                    overwrite: willOverwrite(action), theme: theme)
                Label(status.title, systemImage: status.symbol).font(.callout)
                    .foregroundStyle(status.color).help(status.title)
            }
            .width(min: 150, ideal: 190)
            TableColumn(L10n.string("backup.table.file")) { action in
                let path = showsDestination ? action.dst : action.src
                Text(verbatim: path)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help([path, action.reason?.pattern].compactMap { $0 }.joined(separator: "\n"))
            }
            TableColumn(L10n.string("backup.table.size")) { action in
                Text(
                    ByteCountFormatter.string(
                        fromByteCount: Int64(action.sizeBytes ?? 0),
                        countStyle: .file
                    )
                )
                .font(.caption)
                .foregroundStyle(theme.muted)
            }
        }.tableStyle(.inset(alternatesRowBackgrounds: false)).scrollContentBackground(.hidden)
            .background(theme.panel)
    }

}

/// The same action must carry the same warning in the preview and confirmation.
struct ActionPresentation {
    let title: String
    let symbol: String
    let color: Color

    init(
        _ row: MackeepAction, preview: Bool, restore: Bool, overwrite: Bool, theme: WorkspaceColors
    ) {
        if row.action == "remove_local" {
            title = L10n.string("versions.removeLocal")
            symbol = "trash.fill"
            color = theme.destructive
        } else if overwrite || row.action == "conflict" {
            title = L10n.string(preview ? "backup.restore.replace" : "backup.action.overwritten")
            symbol = "exclamationmark.triangle"
            color = theme.warning
        } else if row.willRemove == true || row.action == "stale_in_backup" {
            title =
                row.willRemove == true
                ? L10n.string(preview ? "backup.action.removeStale" : "backup.action.removedStale")
                : L10n.string("backup.filter.stale")
            symbol = "clock.badge.exclamationmark"
            color = theme.warning
        } else if row.action == "copy" {
            title =
                restore && preview
                ? L10n.string("backup.restore.new")
                : L10n.string(preview ? "backup.action.copy" : "backup.action.copied")
            symbol = "checkmark.circle"
            color = theme.success
        } else {
            switch row.action {
            case "skip_existing":
                title = L10n.string("restore.skip")
                symbol = "minus.circle"
            case "skip_missing":
                title = L10n.string("backup.action.skipMissing")
                symbol = "questionmark.circle"
            case "skip_excluded":
                title = L10n.string("backup.action.skipExcluded")
                symbol = "minus.circle"
            default:
                title = row.action
                symbol = "circle"
            }
            color = theme.muted
        }
    }
}

/// The sheet that confirms a restore.
struct RestoreConfirmationView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the backup section.
    @Bindable var model: BackupModel

    var initialArchive: String?

    /// The environment of the sheet.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.string("backup.restore.title"))
                    .font(.title3.weight(.semibold))
                if model.isRunning, model.plan != nil {
                    ProgressView().controlSize(.small)
                }
            }

            ArchivePicker(
                names: model.archiveNames,
                selection: Binding(
                    get: { model.archive ?? "current" },
                    set: { model.dryRunRestore(archive: $0) }
                )
            ).disabled(model.isRunning)
            if model.plannedCommand == "restore", let plan = model.plan {
                let actions = model.reportActions
                summary(plan.summary, actions: actions)
                restorePlan(actions)
            } else if model.isRunning {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    L10n.string("backup.empty.title"), systemImage: "doc.text.magnifyingglass")
            }

            HStack {
                if let archive = model.archive {
                    Text(archive == "current" ? L10n.string("versions.current") : archive)
                        .font(.caption.monospaced()).foregroundStyle(theme.muted)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(archive)
                }
                Spacer()
                Button(L10n.string("backup.restore.cancel"), role: .cancel) {
                    dismiss()
                }
                Button(L10n.string("backup.restore.confirm")) {
                    model.restore()
                }
                .buttonStyle(WorkspaceButton(primary: true))
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("backup.restore.confirm")
                .disabled(model.isRunning || !canRestore)
            }
        }
        .appError($model.presentedError)
        .onChange(of: model.isPreview) { _, preview in if !preview { dismiss() } }
        .onDisappear { if model.isPreview { model.cancel() } }
        .padding(AppControl.formInset)
        .frame(width: 720, height: 560)
        .workspaceCanvas()
        .onAppear {
            model.dryRunRestore(archive: initialArchive)
        }
    }

    private var canRestore: Bool {
        guard model.plannedCommand == "restore", let summary = model.plan?.summary else {
            return false
        }
        return (summary.actions["copy"] ?? 0) > 0 || (summary.actions["conflict"] ?? 0) > 0
    }

    @ViewBuilder
    private func summary(_ summary: MackeepSummary, actions: [MackeepAction]) -> some View {
        let totals = model.restoreTotals(for: actions)
        let removed = totals?.remove ?? summary.actions["remove_local"] ?? 0
        VStack(alignment: .leading, spacing: AppControl.itemSpacing) {
            if let totals {
                Text(L10n.string("backup.restore.counts", totals.new, totals.replace, totals.skip))
                    .monospacedDigit()
            } else {
                Label(L10n.string("backup.restore.incomplete"), systemImage: "info.circle")
                    .foregroundStyle(theme.warning)
            }
            if removed > 0 {
                Label(
                    L10n.string("versions.removeLocal") + " · " + String(removed),
                    systemImage: "trash.fill"
                )
                .foregroundStyle(theme.destructive)
            }
            let hasReplacements =
                (totals?.replace ?? 0) > 0 || (summary.actions["conflict"] ?? 0) > 0
                || (totals == nil && (summary.actions["copy"] ?? 0) > 0)
            if hasReplacements {
                Label(
                    L10n.string("backup.restore.warning"), systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(theme.warning)
            }
        }
        HStack {
            Text(L10n.string("backup.restore.destination")).font(.headline)
            Spacer()
            if summary.truncated == true {
                Text(L10n.string("backup.plan.truncated")).foregroundStyle(theme.warning)
            }
            Text(L10n.string("backup.rows", actions.count)).monospacedDigit().foregroundStyle(
                theme.muted)
        }
    }

    private func restorePlan(_ actions: [MackeepAction]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(actions.filter { $0.action == "remove_local" }) { row in
                    destination(row).padding(.vertical, 8)
                    Divider()
                }
                ForEach(actions.filter { $0.action != "remove_local" }) { row in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.string("backup.restore.source")).font(.caption)
                                .foregroundStyle(theme.muted)
                            Text(verbatim: row.src).font(.callout.monospaced()).textSelection(
                                .enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    } label: {
                        destination(row)
                    }.padding(.vertical, 8)
                    Divider()
                }
            }.padding(.horizontal, AppControl.barInset)
        }.workspaceSurface()
    }

    private func destination(_ row: MackeepAction) -> some View {
        let status = ActionPresentation(
            row, preview: true, restore: true, overwrite: model.willOverwrite(row), theme: theme)
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: row.dst).font(.callout.monospaced()).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Label(
                L10n.string("backup.restore.row", row.app, status.title), systemImage: status.symbol
            )
            .font(.callout).foregroundStyle(status.color)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
