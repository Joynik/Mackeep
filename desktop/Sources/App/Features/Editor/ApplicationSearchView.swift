import SwiftUI

/// The window that finds the files of an application.
///
/// The folders of the application are searched, the files and the folders
/// that are found can be added to the application.
struct ApplicationSearchView: View {
    @Environment(\.workspaceTheme) private var theme
    /// The model of the search.
    @Bindable var model: ApplicationSearchModel

    /// The editor of the application.
    let editor: ApplicationEditorModel

    /// Closes the window.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.string("editor.search.title"))
                .font(.title3.weight(.semibold))

            LeadingTextField(
                text: $model.searchText,
                placeholder: L10n.string("editor.search.placeholder"),
                onSubmit: { model.search() }
            )
            .appFieldStyle()
            .accessibilityLabel(L10n.string("editor.search.placeholder"))

            Divider()

            if model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label(L10n.string("editor.search.prompt"), systemImage: "magnifyingglass")
                    .font(.callout).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.isSearching && model.results.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.results.isEmpty {
                Text(L10n.string("editor.search.empty"))
                    .font(.callout)
                    .foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.results) { file in
                            if file.id != model.results.first?.id {
                                Divider()
                            }
                            resultRow(file)
                        }
                    }
                }
                .background(theme.soft)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            Divider()

            HStack {
                if !model.results.isEmpty {
                    Text(L10n.string("editor.search.count", model.results.count))
                        .font(.callout)
                        .foregroundStyle(theme.muted)
                    if model.isSearching {
                        ProgressView().controlSize(.small)
                    }
                }
                Spacer()
                Button(L10n.string("editor.search.close")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(AppControl.formInset)
        .frame(width: 710, height: 480)
        .workspaceCanvas()
        // The controls of the window have the same height, so they line up.
        .appControlSize()
    }

    private func resultRow(_ file: FoundFile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: file.isDirectory ? "folder.fill" : "doc")
                .foregroundStyle(file.isDirectory ? theme.link : theme.muted)
                .frame(width: 18)

            Text(file.isXDG ? "XDG" : "HOME")
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.muted)
                .frame(width: 36, alignment: .leading)

            Text(file.relativePath)
                .font(.callout.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(file.url.path)

            Text(file.sizeText)
                .font(.callout.monospacedDigit())
                .foregroundStyle(theme.muted)
                .fixedSize()

            resultActions(file)
                .frame(width: 56)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 37)
    }

    @ViewBuilder
    private func resultActions(_ file: FoundFile) -> some View {
        if model.isKnown(file) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.link)
                .help(L10n.string("editor.search.added"))
        } else {
            HStack(spacing: 4) {
                Button {
                    add(file)
                } label: {
                    Image(systemName: "plus.circle")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.link)
                .help(L10n.string("editor.search.add"))

                Button {
                    exclude(file)
                } label: {
                    Image(systemName: "minus.circle")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.warning)
                .help(L10n.string("editor.search.exclude"))
            }
        }
    }

    /// Add a file to the application.
    ///
    /// - Parameter file: The file that was found.
    private func add(_ file: FoundFile) {
        editor.addPath(
            EditorPath(path: file.relativePath, isXDG: file.isXDG)
        )
        model.search()
    }

    /// Add a file to the exclusions of the application.
    ///
    /// - Parameter file: The file that was found.
    private func exclude(_ file: FoundFile) {
        editor.addExclude(
            EditorPath(path: file.relativePath, isXDG: file.isXDG)
        )
        model.search()
    }
}
