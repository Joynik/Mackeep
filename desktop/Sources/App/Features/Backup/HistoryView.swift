import SwiftUI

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
                GeometryReader { geometry in
                    if geometry.size.width < 820 {
                        compactHistory
                    } else {
                        historyTable
                    }
                }
            }

            HStack {
                Spacer()
                Button(L10n.string("editor.search.close"), role: .cancel) {
                    dismiss()
                }
            }
        }
        .appError($model.presentedError)
        .padding(AppControl.formInset)
        .frame(
            minWidth: 520, idealWidth: min(1000, (NSScreen.main?.visibleFrame.width ?? 1024) - 48),
            maxWidth: 1100, minHeight: 340, idealHeight: 480, maxHeight: 760
        )
        .workspaceCanvas()
        .onAppear { model.loadHistory() }
    }
    private var historyTable: some View {
        Table(model.history) {
            TableColumn(L10n.string("backup.history.date")) { record in
                Text(record.date, format: .dateTime.day().month().year().hour().minute())
                    .monospacedDigit()
            }
            .width(min: 140, ideal: 160)
            TableColumn(L10n.string("backup.history.operation")) { record in
                Text(operation(record))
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
                result(record)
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
                Text(record.message ?? "—").textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(record.message ?? "")
            }
            .width(min: 120, ideal: 180)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden).workspaceSurface()
    }

    private var compactHistory: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(model.history) { record in
                    HStack {
                        Text(record.date, format: .dateTime.day().month().year().hour().minute())
                        Text(operation(record))
                        Text(record.application ?? L10n.string("backup.history.allApplications"))
                        Spacer()
                        result(record)
                    }
                    DisclosureGroup(L10n.string("backup.history.details")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(
                                L10n.string(
                                    "backup.totalFiles", record.files,
                                    Int64(record.bytes).formatted(.byteCount(style: .file))))
                            if let message = record.message {
                                Text(verbatim: message).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }
                    Divider()
                }
            }.padding(AppControl.barInset)
        }.workspaceSurface()
    }

    private func operation(_ record: RunRecord) -> String {
        switch record.command {
        case "backup": L10n.string("backup.command.backup")
        case "restore": L10n.string("backup.command.restore")
        default: record.command
        }
    }

    private func result(_ record: RunRecord) -> some View {
        Label(
            L10n.string(record.succeeded ? "backup.history.success" : "backup.history.failure"),
            systemImage: record.succeeded ? "checkmark.circle" : "exclamationmark.triangle"
        )
        .foregroundStyle(record.succeeded ? theme.success : theme.destructive)
        .help(record.message ?? "")
    }
}
