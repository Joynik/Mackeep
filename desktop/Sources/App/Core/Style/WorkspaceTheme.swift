import SwiftUI

/// Read colors at the point of use, including in sheets and secondary windows.
private struct Themed<Content: View>: View {
    @Environment(\.workspaceTheme) private var theme
    @ViewBuilder let content: (WorkspaceColors) -> Content
    var body: some View { content(theme) }
}

enum ControlTone {
    case standard, primary, selected, inactive

    func fill(_ theme: WorkspaceColors) -> Color {
        switch self {
        case .standard: theme.button
        case .primary: theme.accent
        case .selected: theme.selection
        case .inactive: theme.panel
        }
    }
}

extension View {
    func workspaceCanvas() -> some View {
        Themed { theme in
            self.background(theme.canvas.ignoresSafeArea())
                .toolbarBackground(theme.canvas, for: .windowToolbar)
                .tint(theme.accent)
                .buttonStyle(WorkspaceButton())
        }
    }

    func workspacePicker() -> some View {
        Themed { theme in
            self.pickerStyle(.menu).labelsHidden().buttonStyle(.borderless).tint(theme.text)
                .padding(.horizontal, 10).frame(minHeight: AppControl.height)
                .controlSurface(.standard)
        }
    }

    func workspaceSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Themed { theme in
            self.background(theme.soft, in: shape)
                .overlay { shape.strokeBorder(theme.edge).allowsHitTesting(false) }
        }
    }

    func selectionSurface(_ selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Themed { theme in
            self.background(selected ? theme.selection : Color.clear, in: shape)
                .overlay {
                    if selected {
                        shape.strokeBorder(theme.link.opacity(0.36)).allowsHitTesting(false)
                    }
                }
        }
    }

    func browserSelection(_ selected: Bool) -> some View {
        Themed { theme in
            self.foregroundStyle(theme.text)
                .background {
                    if selected {
                        Color.clear.selectionSurface(true)
                            .padding(.horizontal, -8).padding(.vertical, -2)
                    }
                }
        }
    }

    func controlSurface(_ tone: ControlTone) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return Themed { theme in
            self.background(tone.fill(theme), in: shape)
                .overlay {
                    shape.strokeBorder(tone == .selected ? theme.link.opacity(0.6) : theme.edge)
                        .allowsHitTesting(false)
                }
                .contentShape(shape)
        }
    }

    func inputSurface(focused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Themed { theme in
            self.background(theme.input, in: shape)
                .overlay {
                    shape.strokeBorder(
                        focused ? theme.link : theme.outline, lineWidth: focused ? 2 : 1
                    )
                    .allowsHitTesting(false)
                }
        }
    }
}

struct WorkspaceButton: ButtonStyle {
    @Environment(\.workspaceTheme) private var theme
    var primary = false
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let tone: ControlTone = !enabled ? .inactive : (primary ? .primary : .standard)
        let ink = configuration.role == .destructive ? theme.destructive : theme.text
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(enabled ? (primary ? Color.white : ink) : theme.muted)
            .padding(.horizontal, compact ? 8 : 12)
            .frame(minWidth: 32, minHeight: compact ? AppControl.height : AppControl.actionHeight)
            .controlSurface(tone)
            .brightness(configuration.isPressed ? -0.09 : 0)

    }
}

struct WorkspaceSegments: View {
    @Environment(\.workspaceTheme) private var theme
    @Binding var second: Bool
    let titles: (String, String)
    var body: some View {
        HStack(spacing: 3) {
            ForEach([false, true], id: \.self) { value in
                Button {
                    second = value
                } label: {
                    Text(value ? titles.1 : titles.0)
                        .font(.body.weight(.medium))
                        .foregroundStyle(second == value ? theme.text : theme.muted)
                        .frame(maxWidth: .infinity, minHeight: AppControl.height - 6)
                        .background(
                            second == value ? theme.selection : Color.clear,
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(second == value ? .isSelected : [])
            }
        }.padding(3).inputSurface(focused: false)
    }
}

struct WorkspaceActionBar<Content: View>: View {
    @Environment(\.workspaceTheme) private var theme
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: AppControl.barInset) { content }
            .padding(AppControl.barInset)
            .background(theme.panel)
    }
}
