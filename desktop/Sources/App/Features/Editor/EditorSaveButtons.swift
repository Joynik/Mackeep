import SwiftUI

enum EditorSaveAction {
    case save, saveAndClose
}

/// Both editors keep Command-S separate from the confirmed close action.
struct EditorSaveButtons: View {
    let canSave: Bool
    let save: (EditorSaveAction) -> Void
    @State private var confirmingClose = false

    var body: some View {
        HStack(spacing: AppControl.barInset) {
            Button(L10n.string("editor.save")) { save(.save) }
                .keyboardShortcut("s", modifiers: .command)
                .accessibilityIdentifier("editor.save")

            Button(L10n.string("editor.saveAndClose")) { confirmingClose = true }
                .buttonStyle(WorkspaceButton(primary: true))
                .accessibilityIdentifier("editor.saveAndClose")
                .alert(L10n.string("editor.close.question"), isPresented: $confirmingClose) {
                    Button(L10n.string("editor.create.cancel"), role: .cancel) {}
                        .accessibilityIdentifier("editor.close.cancel")
                    Button(L10n.string("editor.saveAndClose")) {
                        if canSave { save(.saveAndClose) }
                    }
                    .accessibilityIdentifier("editor.close.confirm")
                }
        }
        .fixedSize()
        .disabled(!canSave)
    }
}
