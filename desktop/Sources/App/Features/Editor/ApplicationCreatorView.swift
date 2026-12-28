import SwiftUI

/// The sheet that creates an application.
struct ApplicationCreatorView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the creation.
    @Bindable var model: ApplicationCreatorModel

    /// Personal identifiers and library titles keyed by identifier.
    let existing: Set<String>
    var library: [String: String] = [:]

    /// The callback called when the application is created.
    let onCreate: (String) -> Void

    /// The error shown to the user, when there is one.
    @State private var presentedError: AppError?

    /// Closes the sheet.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(
                model.source == nil
                    ? L10n.string("editor.create.title")
                    : L10n.string("editor.create.copyTitle")
            )
            .font(.title3.weight(.semibold))

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.string("editor.create.name.placeholder"))
                LeadingTextField(text: $model.displayName)
                    .appFieldStyle()
                    .accessibilityLabel(L10n.string("editor.create.name.placeholder"))
                    .accessibilityIdentifier("editor.create.name")
                Text(L10n.string("editor.create.identifier.placeholder")).padding(.top, 6)
                LeadingTextField(text: $model.name)
                    .appFieldStyle()
                    .accessibilityLabel(L10n.string("editor.create.identifier.placeholder"))
                    .accessibilityIdentifier("editor.create.identifier")
            }.padding(16).workspaceSurface()

            if !model.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.issues) { issue in
                        Label(
                            issue.message,
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(
                            issue.severity == .error ? theme.destructive : theme.warning)
                    }
                }
            }

            HStack {
                Spacer()
                Button(L10n.string("editor.create.cancel"), role: .cancel) {
                    dismiss()
                }
                Button(L10n.string("editor.create.create")) {
                    create()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(WorkspaceButton(primary: true))
                .disabled(!model.canCreate)
                .accessibilityIdentifier("editor.create.confirm")
            }
        }
        .padding(AppControl.formInset)
        .frame(width: 460)
        .workspaceCanvas()
        // The controls of the window have the same height, so they line up.
        .appControlSize()
        .appError($presentedError)
        .onChange(of: existing, initial: true) {
            model.validate(existing: existing, library: library)
        }
        .onChange(of: library) {
            model.validate(existing: existing, library: library)
        }
    }

    /// Create the application.
    private func create() {
        model.validate(existing: existing, library: library)
        guard model.canCreate else { return }
        do {
            let identifier: String = try model.create()
            onCreate(identifier)
        } catch {
            presentedError = AppError(
                title: L10n.string("error.save.title"),
                message: error.localizedDescription
            )
        }
    }
}
