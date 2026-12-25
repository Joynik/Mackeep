import SwiftUI

/// Persistent identifiers are independent of translated labels and macOS appearance.
enum WorkspacePalette: String, CaseIterable, Identifiable {
    case graphite, midnight, charcoal, grey, dracula
    case snow, mist, sage, sand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .graphite: L10n.string("settings.palette.graphite")
        case .midnight: L10n.string("settings.palette.midnight")
        case .grey: L10n.string("settings.palette.grey")
        case .charcoal: L10n.string("settings.palette.charcoal")
        case .dracula: L10n.string("settings.palette.dracula")
        case .snow: L10n.string("settings.palette.snow")
        case .mist: L10n.string("settings.palette.mist")
        case .sage: L10n.string("settings.palette.sage")
        case .sand: L10n.string("settings.palette.sand")
        }
    }

    var isDark: Bool {
        switch self {
        case .graphite, .midnight, .charcoal, .grey, .dracula: true
        case .snow, .mist, .sage, .sand: false
        }
    }

    static func saved(_ name: String?, dark: Bool) -> Self {
        if let name, let choice = Self(rawValue: name), choice.isDark == dark { return choice }
        return dark ? .midnight : .snow
    }

    var colors: WorkspaceColors {
        switch self {
        case .graphite:
            WorkspaceColors(
                dark: true, canvas: 0x171b1e, panel: 0x1e2629, sidebar: 0x192023,
                soft: 0x222b2e, input: 0x121719, outline: 0x717d82, selection: 0x29383d,
                button: 0x334247, accent: 0x397575, link: 0x8dcac5, muted: 0xa4b6b8)
        case .midnight:
            WorkspaceColors(
                dark: true, canvas: 0x191e28, panel: 0x1e2633, sidebar: 0x151c2b,
                soft: 0x242d3b, input: 0x141c29, outline: 0x6e7b8e, selection: 0x304d73,
                button: 0x354359, accent: 0x3168ad, link: 0x96c6ff, muted: 0xb6c4d9)
        case .grey:
            WorkspaceColors(
                dark: true, canvas: 0x262626, panel: 0x303030, sidebar: 0x292929,
                soft: 0x363636, input: 0x202020, outline: 0x858585, selection: 0x494949,
                button: 0x444444, accent: 0x636363, link: 0xd9d9d9, muted: 0xbfbfbf,
                monochrome: true)
        case .charcoal:
            WorkspaceColors(
                dark: true, canvas: 0x19191b, panel: 0x222225, sidebar: 0x1c1c1f,
                soft: 0x29292d, input: 0x131315, outline: 0x7a7b80, selection: 0x393b43,
                button: 0x3a3a40, accent: 0x555e74, link: 0xc2cbe1, muted: 0xb8b8c0)
        case .dracula:
            WorkspaceColors(
                dark: true, canvas: 0x282a36, panel: 0x222430, sidebar: 0x1e1f29,
                soft: 0x303341, input: 0x1b1c26, outline: 0x7b8094, selection: 0x44475a,
                button: 0x43465a, accent: 0x7152aa, link: 0xd2afff, muted: 0xbfc3df)
        case .snow:
            WorkspaceColors(
                dark: false, canvas: 0xffffff, panel: 0xf8f9fb, sidebar: 0xeff3ff,
                soft: 0xf2f5fa, input: 0xffffff, outline: 0x828996, selection: 0xd6e7ff,
                button: 0xe6edf7, accent: 0x2164b9, link: 0x115eb6, muted: 0x5b6474)
        case .mist:
            WorkspaceColors(
                dark: false, canvas: 0xf8f8fa, panel: 0xeff0f4, sidebar: 0xe5e6eb,
                soft: 0xedeef2, input: 0xffffff, outline: 0x84868f, selection: 0xdcdcea,
                button: 0xe1e2ea, accent: 0x585b89, link: 0x525585, muted: 0x595c69)
        case .sage:
            WorkspaceColors(
                dark: false, canvas: 0xf8fbf9, panel: 0xeff5f1, sidebar: 0xe3efe9,
                soft: 0xedf4ef, input: 0xffffff, outline: 0x7e8a87, selection: 0xcce6dc,
                button: 0xdbeae2, accent: 0x246956, link: 0x205f50, muted: 0x50665e)
        case .sand:
            WorkspaceColors(
                dark: false, canvas: 0xfffcf6, panel: 0xf8f4ec, sidebar: 0xf3ecdf,
                soft: 0xf6f1e8, input: 0xfffefa, outline: 0x8d8882, selection: 0xefe0c8,
                button: 0xede4d6, accent: 0x88572d, link: 0x75461c, muted: 0x695f52)
        }
    }
}

struct WorkspaceColors {
    let dark: Bool
    let canvas, panel, sidebar, soft, input, outline, selection, button, accent, link, muted: Color
    let monochrome: Bool
    var text: Color {
        monochrome ? Color(white: 0.96) : dark ? Color(rgb: 0xf4f6fb) : Color(rgb: 0x20242c)
    }
    var success: Color { monochrome ? link : Color(rgb: dark ? 0x55dba0 : 0x08774c) }
    var warning: Color { monochrome ? link : Color(rgb: dark ? 0xffbd76 : 0x904600) }
    var destructive: Color { monochrome ? text : Color(rgb: dark ? 0xffbab4 : 0xa41b25) }
    var edge: Color { (dark ? Color.white : Color.black).opacity(0.11) }

    init(
        dark: Bool, canvas: Int, panel: Int, sidebar: Int, soft: Int, input: Int,
        outline: Int, selection: Int, button: Int, accent: Int, link: Int, muted: Int,
        monochrome: Bool = false
    ) {
        self.monochrome = monochrome
        self.dark = dark
        self.canvas = Color(rgb: canvas)
        self.panel = Color(rgb: panel)
        self.sidebar = Color(rgb: sidebar)
        self.soft = Color(rgb: soft)
        self.input = Color(rgb: input)
        self.outline = Color(rgb: outline)
        self.selection = Color(rgb: selection)
        self.button = Color(rgb: button)
        self.accent = Color(rgb: accent)
        self.link = Color(rgb: link)
        self.muted = Color(rgb: muted)
    }
}

extension Color {
    fileprivate init(rgb: Int) {
        self.init(
            .sRGB, red: Double(rgb >> 16) / 255,
            green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

extension EnvironmentValues {
    @Entry var workspaceTheme = WorkspacePalette.snow.colors
}

/// Follow the actual appearance of each window, including automatic system changes.
private struct WorkspaceAppearance: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let dark, light: WorkspacePalette

    func body(content: Content) -> some View {
        content.environment(\.workspaceTheme, (scheme == .dark ? dark : light).colors)
    }
}

extension View {
    @MainActor func workspaceAppearance(_ environment: AppEnvironment) -> some View {
        modifier(
            WorkspaceAppearance(dark: environment.darkPalette, light: environment.lightPalette)
        )
        .preferredColorScheme(environment.appearance.colorScheme)
    }
}
