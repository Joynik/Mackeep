import SwiftUI

/// The look of the controls of the application.
///
/// Fields, menus and adjacent buttons share a row height. Standalone actions are taller.
enum AppControl {
    static let height: CGFloat = 28
    static let actionHeight: CGFloat = 32
    static let formInset: CGFloat = 24
    static let barInset: CGFloat = 12
    static let itemSpacing: CGFloat = 8
    static let fieldInset: CGFloat = 8
}

extension View {
    /// Make the controls of the view the size of all the controls.
    ///
    /// The buttons and the lists of macOS grow with the large control size,
    /// the fields keep their own size, so they get their height from the
    /// style of the fields.
    func appControlSize() -> some View {
        controlSize(.large)
    }

    func appSwitchSize() -> some View {
        toggleStyle(.switch).controlSize(.small)
    }
}

struct WorkspaceToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title).font(.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: AppControl.itemSpacing)
            Toggle(title, isOn: $isOn).labelsHidden().appSwitchSize()
        }.frame(minHeight: AppControl.height)
    }
}

struct FolderField: View {
    @Binding var path: String
    let title: String
    let choose: String
    var commit: (() -> Void)?

    var body: some View {
        HStack(spacing: AppControl.itemSpacing) {
            LeadingTextField(
                text: $path, monospaced: true, onSubmit: commit, onEditingEnded: commit
            )
            .appFieldStyle()
            .accessibilityLabel(title)
            Button {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.allowsMultipleSelection = false
                panel.directoryURL = EditorPath.homeDirectory
                if panel.runModal() == .OK, let url = panel.url {
                    path = url.path
                    commit?()
                }
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(WorkspaceButton(compact: true))
            .accessibilityLabel(choose + " · " + title)
            .help(choose)
        }
    }
}

/// Draw the focus border around the entire padded control.
private struct AppFieldFrame: ViewModifier {
    var isFocused = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, AppControl.fieldInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: AppControl.height)
            .inputSurface(focused: isFocused)
    }
}

/// Present persistence and command failures at the view that owns them.
extension View {
    func appError(_ error: Binding<AppError?>) -> some View {
        alert(
            error.wrappedValue?.title ?? "",
            isPresented: Binding(
                get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } }
            )
        ) {
            Button(L10n.string("error.dismiss"), role: .cancel) { error.wrappedValue = nil }
        } message: {
            Text(error.wrappedValue?.message ?? "")
        }
    }
}

/// A single-line field with explicit native alignment, independent of Form defaults.
struct LeadingTextField: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var text: String
    @Binding private var isFocused: Bool
    var placeholder: String?
    var monospaced = false
    var onSubmit: (() -> Void)?
    var onEditingEnded: (() -> Void)?

    init(
        text: Binding<String>,
        placeholder: String? = nil,
        monospaced: Bool = false,
        onSubmit: (() -> Void)? = nil,
        onEditingEnded: (() -> Void)? = nil
    ) {
        _text = text
        _isFocused = .constant(false)
        self.placeholder = placeholder
        self.monospaced = monospaced
        self.onSubmit = onSubmit
        self.onEditingEnded = onEditingEnded
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusReportingTextField(frame: .zero)
        field.stringValue = text
        field.focusRingType = .none
        field.onFocus = { [weak coordinator = context.coordinator] in
            coordinator?.field.isFocused = true
        }
        field.isBezeled = false
        field.drawsBackground = false
        field.alignment = .left
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.field = self
        if field.stringValue != text { field.stringValue = text }
        field.isEnabled = isEnabled
        field.placeholderString = placeholder
        field.font =
            monospaced
            ? .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            : .systemFont(ofSize: NSFont.systemFontSize)
        field.alignment = .left
        (field.currentEditor() as? NSTextView)?.alignment = .left
    }

    func makeCoordinator() -> Coordinator { Coordinator(field: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: LeadingTextField

        init(field: LeadingTextField) { self.field = field }

        func controlTextDidChange(_ notification: Notification) {
            guard let control = notification.object as? NSTextField else { return }
            field.text = control.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            field.isFocused = false
            field.onEditingEnded?()
        }

        func control(
            _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
        ) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)),
                let onSubmit = field.onSubmit
            else { return false }
            guard !textView.hasMarkedText() else { return false }
            onSubmit()
            return true
        }
    }
}

extension LeadingTextField {
    func appFieldStyle(search: Bool = false) -> some View {
        StyledLeadingTextField(field: self, search: search)
    }

    private struct StyledLeadingTextField: View {
        @Environment(\.workspaceTheme) private var theme
        var field: LeadingTextField
        let search: Bool
        @State private var isFocused = false

        var body: some View {
            var field = field
            field._isFocused = $isFocused
            return HStack(spacing: 6) {
                if search { Image(systemName: "magnifyingglass").foregroundStyle(theme.muted) }
                field
            }.modifier(AppFieldFrame(isFocused: isFocused))
        }
    }
}

private final class FocusReportingTextField: NSTextField {
    var onFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus?()
        return true
    }

    override func selectText(_ sender: Any?) {
        super.selectText(sender)
        if currentEditor() != nil { onFocus?() }
    }
}

/// A field label whose hint is available on hover and on click.
struct FieldInfoLabel: View {
    @Environment(\.workspaceTheme) private var theme
    let title: String
    let hint: String
    var iconOnly = false
    @State private var showsHint = false

    var body: some View {
        HStack(spacing: 6) {
            if !iconOnly { Text(title) }
            Button {
                showsHint.toggle()
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.muted)
            .accessibilityLabel(title)
            .help(hint)
            .popover(isPresented: $showsHint) {
                Text(hint)
                    .font(.callout)
                    .padding(12)
                    .frame(idealWidth: 260)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
