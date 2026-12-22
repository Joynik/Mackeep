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
                let replaces = willOverwrite(action)
                Label {
                    if replaces {
                        Text(
                            isPreview
                                ? L10n.string("backup.restore.replace")
                                : L10n.string("backup.action.overwritten"))
                    } else if action.willRemove == true {
                        Text(
                            isPreview
                                ? L10n.string("backup.action.removeStale")
                                : L10n.string("backup.action.removedStale"))
                    } else {
                        Text(actionTitle(action.action))
                    }
                } icon: {
                    Image(
                        systemName: replaces ? "exclamationmark.triangle" : icon(for: action.action)
                    )
                    .foregroundStyle(replaces ? .orange : color(for: action.action))
                }
                .font(.callout)
            }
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
        }.scrollContentBackground(.hidden).background(theme.panel)
    }

    /// Translate protocol action codes without changing the CLI contract.
    private func actionTitle(_ action: String) -> String {
        switch action {
        case "copy": L10n.string(isPreview ? "backup.action.copy" : "backup.action.copied")
        case "skip_excluded": L10n.string("backup.action.skipExcluded")
        case "skip_missing": L10n.string("backup.action.skipMissing")
        case "conflict": L10n.string("backup.action.conflict")
        case "stale_in_backup": L10n.string("backup.filter.stale")
        default: action
        }
    }

    /// The symbol of a kind of action.
    private func icon(for action: String) -> String {
        switch action {
        case "copy": "checkmark.circle"
        case "skip_excluded": "minus.circle"
        case "skip_missing": "questionmark.circle"
        case "conflict": "exclamationmark.triangle"
        case "stale_in_backup": "clock.badge.exclamationmark"
        default: "circle"
        }
    }

    /// The color of a kind of action.
    private func color(for action: String) -> Color {
        switch action {
        case "copy": .green
        case "conflict": .orange
        case "stale_in_backup": .yellow
        default: .secondary
        }
    }
}

/// The sheet that confirms a restore.
struct RestoreConfirmationView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the backup section.
    @Bindable var model: BackupModel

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

            if model.plannedCommand == "restore", let plan = model.plan {
                let actions = model.reportActions
                let copies = actions.filter { $0.action == "copy" }
                let replacements = copies.count(where: model.willOverwrite)
                Text(
                    L10n.string(
                        "backup.restore.counts", copies.count - replacements, replacements,
                        actions.count - copies.count)
                )
                .font(.callout)
                if replacements > 0 || (plan.summary.actions["conflict"] ?? 0) > 0 {
                    Label(
                        L10n.string("backup.restore.warning"),
                        systemImage: "exclamationmark.triangle"
                    )
                    .foregroundStyle(.orange)
                }
                if plan.summary.truncated == true {
                    Text(L10n.string("backup.plan.truncated")).foregroundStyle(theme.muted)
                }
                Text(L10n.string("backup.restore.destination")).font(.headline)
                restorePlan(actions)
            } else if model.isRunning {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    L10n.string("backup.empty.title"), systemImage: "doc.text.magnifyingglass")
            }

            HStack {
                Spacer()
                Button(L10n.string("backup.restore.cancel"), role: .cancel) {
                    dismiss()
                }
                Button(L10n.string("backup.restore.confirm")) {
                    model.restore()
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("backup.restore.confirm")
                .disabled(model.isRunning || !canRestore)
            }
        }
        .appError($model.presentedError)
        .onChange(of: model.isPreview) { _, preview in if !preview { dismiss() } }
        .onDisappear { if model.isPreview { model.cancel() } }
        .padding(20)
        .frame(width: 720, height: 560)
        .workspaceCanvas()
        .onAppear {
            model.dryRunRestore()
        }
    }

    private var canRestore: Bool {
        guard model.plannedCommand == "restore", let summary = model.plan?.summary else {
            return false
        }
        return (summary.actions["copy"] ?? 0) > 0 || (summary.actions["conflict"] ?? 0) > 0
    }

    private func restorePlan(_ actions: [MackeepAction]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(actions) { action in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.string("backup.restore.source"))
                                .font(.caption)
                                .foregroundStyle(theme.muted)
                            Text(verbatim: action.src)
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: action.dst)
                                    .font(.callout.monospaced())
                                    .textSelection(.enabled)
                                Text(
                                    L10n.string(
                                        "backup.restore.row", action.app, actionTitle(action))
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    model.willOverwrite(action) ? Color.orange : Color.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 2)
                    }
                    .padding(.vertical, 8)
                    Divider()
                }
            }
        }
        .frame(minHeight: 260)
    }

    private func actionTitle(_ action: MackeepAction) -> String {
        switch action.action {
        case "copy":
            if model.willOverwrite(action) {
                L10n.string("backup.restore.replace")
            } else {
                L10n.string("backup.restore.new")
            }
        case "skip_missing": L10n.string("backup.action.skipMissing")
        case "skip_excluded": L10n.string("backup.action.skipExcluded")
        default: L10n.string("backup.filter.skipped")
        }
    }

}

/// The sheet that shows the history of the runs.
struct HistoryView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the backup section.
    @Bindable var model: BackupModel

    /// The environment of the sheet.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.string("backup.history.title"))
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(role: .destructive) {
                    model.clearHistory()
                } label: {
                    Label(L10n.string("backup.history.clear"), systemImage: "trash")
                }
                .disabled(model.history.isEmpty)
            }

            if model.history.isEmpty {
                Text(L10n.string("backup.history.empty"))
                    .foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Table(model.history) {
                    TableColumn(L10n.string("backup.history.date")) { record in
                        Text(record.date, format: .dateTime.day().month().year().hour().minute())
                            .monospacedDigit()
                    }
                    .width(min: 140, ideal: 160)
                    TableColumn(L10n.string("backup.history.operation")) { record in
                        Text(
                            record.command == "backup"
                                ? L10n.string("backup.command.backup")
                                : record.command == "restore"
                                    ? L10n.string("backup.command.restore") : record.command)
                    }
                    .width(min: 100, ideal: 120)
                    TableColumn(L10n.string("backup.table.application")) { record in
                        Text(record.application ?? L10n.string("backup.history.allApplications"))
                            .lineLimit(1)
                            .help(
                                record.application ?? L10n.string("backup.history.allApplications"))
                    }
                    .width(min: 100, ideal: 140)
                    TableColumn(L10n.string("backup.history.result")) { record in
                        Label(
                            L10n.string(
                                record.succeeded
                                    ? "backup.history.success" : "backup.history.failure"),
                            systemImage: record.succeeded
                                ? "checkmark.circle" : "exclamationmark.triangle"
                        )
                        .foregroundStyle(record.succeeded ? Color.green : Color.red)
                        .help(record.message ?? "")
                    }
                    .width(min: 100, ideal: 120)
                    TableColumn(L10n.string("backup.history.files")) { record in
                        Text(record.files, format: .number)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(70)
                    TableColumn(L10n.string("backup.table.size")) { record in
                        Text(
                            ByteCountFormatter.string(
                                fromByteCount: Int64(record.bytes), countStyle: .file)
                        )
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 80, ideal: 100)
                    TableColumn(L10n.string("backup.history.details")) { record in
                        Text(record.message ?? "—")
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(record.message ?? "")
                    }
                    .width(min: 120, ideal: 180)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .scrollContentBackground(.hidden).workspaceSurface()
            }

            HStack {
                Spacer()
                Button(L10n.string("backup.restore.cancel"), role: .cancel) {
                    dismiss()
                }
            }
        }
        .appError($model.presentedError)
        .padding(20)
        .frame(width: 1000, height: 480)
        .workspaceCanvas()
        .onAppear { model.loadHistory() }
    }
}
