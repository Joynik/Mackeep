import SwiftUI

/// The backup section: the plan of the runs, the runs and their history.
struct BackupView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the section.
    @Bindable var model: BackupModel
    @Environment(AppEnvironment.self) private var environment

    /// Whether the history is shown.
    @State private var showsHistory = false

    var body: some View {
        VStack(spacing: 0) {
            if model.displayedCommand != nil {
                actions.frame(maxWidth: .infinity, alignment: .leading).background(theme.panel)
                Divider()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle(L10n.string("section.backup.title"))
        .appError(
            Binding(
                get: { model.restoreStart == nil ? model.presentedError : nil },
                set: { model.presentedError = $0 })
        )
        .confirmationDialog(
            L10n.string("versions.warning"),
            isPresented: Binding(
                get: { model.removalApproval != nil },
                set: { if !$0 { model.removalApproval = nil } }),
            titleVisibility: .visible, presenting: model.removalApproval
        ) { approval in
            Button(L10n.string("backup.previewPlan")) { model.dryRun() }
            Button(L10n.string("backup.run"), role: .destructive) {
                model.approvedToken = approval.token
                model.backup()
            }
            Button(L10n.string("backup.restore.cancel"), role: .cancel) {}
        } message: { approval in
            Text(L10n.string("versions.remove", approval.count, approval.total))
        }
        // The controls of the window have the same height, so they line up.
        .appControlSize()
        .buttonStyle(WorkspaceButton())
        .sheet(item: $model.restoreStart) { start in
            RestoreWizard(model: model, start: start)
        }
        .sheet(isPresented: $showsHistory) {
            HistoryView(model: model)
        }
        .onAppear {
            model.loadHistory()
        }
    }

    /// The buttons of the section.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                operationButtons
                Spacer(minLength: 12)
                utilityButtons
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) { operationButtons }
                HStack(spacing: 12) { utilityButtons }
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private var operationButtons: some View {
        if model.displayedCommand != nil {
            previewButton
        }
        if model.isPreview, model.displayedCommand == "backup", model.plan != nil {
            backupButton.buttonStyle(WorkspaceButton(primary: true))
        } else {
            backupButton
        }

        Button {
            model.restoreStart = RestoreStart()
        } label: {
            Label(L10n.string("backup.restore") + "…", systemImage: "arrow.down.circle")
        }
        .accessibilityIdentifier("backup.restore")
        .disabled(model.isRunning)
        .fixedSize()
    }

    @ViewBuilder
    private var utilityButtons: some View {
        if model.isRunning && model.canCancel {
            Button(role: .destructive) {
                model.cancel()
            } label: {
                Label(L10n.string("backup.cancel"), systemImage: "stop.circle")
            }
            .disabled(model.isStopping)
            .fixedSize()
            if model.isStopping { Text(L10n.string("backup.stopping")).font(.caption) }
        }

        Button {
            showsHistory = true
        } label: {
            Label(L10n.string("backup.history"), systemImage: "clock.arrow.circlepath")
        }
        .fixedSize()

        FieldInfoLabel(
            title: L10n.string("backup.mode.title"),
            hint: L10n.string("backup.mode.hint"), iconOnly: true)
    }

    private var previewButton: some View {
        Button {
            model.dryRun()
        } label: {
            Label(L10n.string("backup.previewPlan"), systemImage: "list.bullet.clipboard")
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(model.isRunning)
        .fixedSize()
    }

    private var backupButton: some View {
        Button {
            model.backup()
        } label: {
            Label(L10n.string("backup.run"), systemImage: "arrow.up.circle")
        }
        .accessibilityIdentifier("backup.run")
        .keyboardShortcut("b", modifiers: .command)
        .disabled(model.isRunning)
        .fixedSize()
    }

    /// The latest preview or execution report.
    @ViewBuilder
    private var content: some View {
        if model.displayedCommand != nil {
            report
        } else {
            empty
        }
    }

    /// Plans and execution results use the same table, with an explicit operation heading.
    private var report: some View {
        let all = model.reportActions
        let rows = all.filter { model.filter.matches($0) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                let operation =
                    model.displayedCommand == "restore"
                    ? L10n.string("backup.command.restore") : L10n.string("backup.command.backup")
                Text(model.isPreview ? L10n.string("backup.result.preview", operation) : operation)
                    .font(.headline)
                if model.isRunning { ProgressView().controlSize(.small) }
                if let record = model.lastRun {
                    Label(
                        L10n.string(
                            record.succeeded
                                ? "backup.history.success" : "backup.history.failure"),
                        systemImage: record.succeeded
                            ? "checkmark.circle" : "exclamationmark.triangle"
                    )
                    .foregroundStyle(record.succeeded ? theme.success : theme.destructive)
                    .accessibilityIdentifier(record.succeeded ? "backup.success" : "backup.failure")
                }
                Spacer()
            }
            .padding(12)

            if model.isRunning {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    HStack {
                        if let app = model.activeApplication {
                            Text(verbatim: app).lineLimit(1).truncationMode(.middle)
                        }
                        let idle = timeline.date.timeIntervalSince(model.lastActivity) >= 10
                        if model.activeApplication == nil || idle {
                            Text(L10n.string("backup.awaiting"))
                        }
                        Spacer()
                        Text(L10n.string("backup.processed", model.processedFiles))
                            .monospacedDigit()
                    }.font(.callout).foregroundStyle(theme.muted).padding(.horizontal, 12)
                }
            }
            if let message = model.lastRun?.message {
                if message != L10n.string("backup.cancelled") {
                    Label(
                        L10n.string("backup.reviewError"), systemImage: "exclamationmark.triangle"
                    )
                    .font(.callout).foregroundStyle(theme.destructive).padding(.horizontal, 12)
                }
                Text(verbatim: message)
                    .font(.callout)
                    .foregroundStyle(theme.muted)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
            }

            HStack {
                Picker("", selection: $model.filter) {
                    ForEach(model.availableFilters) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .workspacePicker()
                .frame(minWidth: 130, alignment: .leading)

                if let summary = model.summary {
                    let files = !model.isPreview ? summary.files : nil
                    let size = Int64(summary.totalBytes).formatted(.byteCount(style: .file))
                    let totals = L10n.string(
                        files == nil ? "backup.totalEntries" : "backup.totalFiles",
                        files ?? summary.restoreTotals?.entries ?? summary.totalActions, size)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            L10n.string(
                                summary.truncated == true ? "backup.shownLoaded" : "backup.shown",
                                rows.count, all.count))
                        Text(totals).foregroundStyle(theme.muted)
                    }.font(.callout).monospacedDigit()
                }

                Spacer(minLength: 12)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if model.summary?.truncated == true {
                Text(L10n.string("backup.result.truncated"))
                    .font(.caption)
                    .foregroundStyle(theme.warning)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            PlanTableView(
                actions: rows, isPreview: model.isPreview,
                showsDestination: model.displayedCommand == "restore",
                willOverwrite: model.willOverwrite)
        }
    }

}

extension BackupView {
    private var empty: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label(L10n.string("settings.storage.title"), systemImage: "externaldrive")
                            .foregroundStyle(theme.link).font(.headline)
                        Spacer()
                        utilityButtons
                    }
                    Text(environment.settings.backupDirectory)
                        .font(.title3.weight(.semibold)).textSelection(.enabled)
                    Text(L10n.string("backup.previewHint")).foregroundStyle(theme.muted)
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            previewButton.buttonStyle(WorkspaceButton(primary: true))
                            operationButtons
                        }.fixedSize()
                        VStack(alignment: .leading) {
                            previewButton.buttonStyle(WorkspaceButton(primary: true))
                            operationButtons
                        }
                    }
                }
                .padding(22).frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [theme.accent.opacity(0.19), theme.soft],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16).strokeBorder(theme.edge)
                        .allowsHitTesting(false)
                }

                CardView(title: L10n.string("filter.applications.enabled")) {
                    VStack(spacing: 0) {
                        summary(
                            "section.applications.title", "square.grid.2x2",
                            environment.applications.syncedApps.count)
                        if environment.settings.projectsEnabled {
                            Divider()
                            summary(
                                "section.projects.title", "folder",
                                environment.projects.projects.filter(\.enabled).count)
                        }
                    }
                }
                CardView(title: L10n.string("backup.history.title")) {
                    VStack(spacing: 0) {
                        if model.history.isEmpty {
                            Text(L10n.string("backup.history.empty")).foregroundStyle(
                                theme.muted
                            )
                            .padding()
                        }
                        ForEach(model.history.prefix(4)) { record in
                            if record.id != model.history.first?.id { Divider() }
                            HStack(spacing: 12) {
                                Image(
                                    systemName: record.succeeded
                                        ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                                )
                                .foregroundStyle(
                                    record.succeeded ? theme.success : theme.destructive
                                )
                                .accessibilityLabel(
                                    L10n.string(
                                        record.succeeded
                                            ? "backup.history.success" : "backup.history.failure"))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(
                                        L10n.string(
                                            record.command == "restore"
                                                ? "backup.command.restore" : "backup.command.backup"
                                        ))
                                    Text(
                                        record.application
                                            ?? L10n.string("backup.history.allApplications")
                                    )
                                    .font(.caption).foregroundStyle(theme.muted)
                                }
                                Spacer()
                                Text(
                                    record.date,
                                    format: .dateTime.day().month().year().hour().minute()
                                )
                                .foregroundStyle(theme.muted)
                            }.padding(14)
                        }
                    }
                }
            }.frame(maxWidth: 760).padding(24).frame(maxWidth: .infinity)
        }
    }

    private func summary(_ key: String, _ icon: String, _ count: Int) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(theme.link).frame(width: 22)
            Text(L10n.string(key))
            Spacer()
            Text(count, format: .number).monospacedDigit()
        }.padding(14)
    }

}
