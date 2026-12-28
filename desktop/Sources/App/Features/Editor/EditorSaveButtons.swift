import SwiftUI

enum EditorSaveAction {
    case save, saveAndClose
}

/// Command-S saves without closing either editor.
struct EditorSaveButtons: View {
    let canSave: Bool
    let save: (EditorSaveAction) -> Void

    var body: some View {
        HStack(spacing: AppControl.barInset) {
            Button(L10n.string("editor.save")) { save(.save) }
                .keyboardShortcut("s", modifiers: .command)
                .accessibilityIdentifier("editor.save")

            Button(L10n.string("editor.saveAndClose")) { save(.saveAndClose) }
                .buttonStyle(WorkspaceButton(primary: true))
                .accessibilityIdentifier("editor.saveAndClose")
        }
        .fixedSize()
        .disabled(!canSave)
    }
}
