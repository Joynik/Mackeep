import SwiftUI

struct ProjectRecoveryView: View {
    @Environment(\.workspaceTheme) private var theme
    let model: ProjectsModel
    @Environment(\.dismiss) private var dismiss
    @State private var archives: [String] = []
    @State private var version = "current"
    @State private var projects: [MackeepProject] = []
    @State private var busy = true
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.string("versions.recover")).font(.title3.weight(.semibold))
                Text(L10n.string("versions.roots")).foregroundStyle(theme.muted)
                ArchivePicker(names: archives, selection: $version)
                    .disabled(busy)
                if let error {
                    Text(error).foregroundStyle(theme.destructive).textSelection(.enabled)
                }
                List($projects) { $project in
                    VStack(alignment: .leading) {
                        Text(project.name).font(.body.weight(.medium))
                        FolderField(
                            path: $project.root,
                            title: L10n.string("projects.root") + " · " + project.name,
                            choose: L10n.string("projects.chooseRoot"))
                    }.padding(.vertical, AppControl.itemSpacing)
                }.disabled(busy).scrollContentBackground(.hidden).workspaceSurface()
            }.padding(AppControl.formInset)
            Divider()
            WorkspaceActionBar {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(L10n.string("editor.create.cancel"), role: .cancel) { dismiss() }.disabled(
                    busy)
                Button(L10n.string("versions.recover")) {
                    Task { await recover(save: true) }
                }
                .buttonStyle(WorkspaceButton(primary: true))
                .disabled(busy || projects.isEmpty || projects.contains { !$0.root.hasPrefix("/") })
            }
        }
        .frame(minWidth: 592, idealWidth: 640, minHeight: 412, idealHeight: 500)
        .workspaceCanvas()
        .interactiveDismissDisabled(busy)
        .task {
            do {
                let config = try await model.recoveryConfig()
                archives = config.archives ?? []
                if config.cloudArchives == true, let latest = archives.first {
                    version = latest
                }
                await recover(save: false)
            } catch {
                self.error = error.localizedDescription
                busy = false
            }
        }
        .onChange(of: version) {
            if !busy { Task { await recover(save: false) } }
        }
    }

    private func recover(save: Bool) async {
        busy = true
        error = nil
        defer { busy = false }
        if !save { projects = [] }
        do {
            projects = try await model.recover(version: version, mappings: save ? projects : nil)
            if save { dismiss() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
