import SwiftUI

/// One search field and accessible filter menu for both browsers.
struct BrowserTools<Filter: Hashable & Identifiable, Actions: View>: View {
    @Environment(\.workspaceTheme) private var theme
    @Binding var search: String
    let placeholder: String
    let filter: String
    let active: Bool
    @Binding var selection: Filter
    let options: [Filter]
    let title: KeyPath<Filter, String>
    @State private var showsFilters = false
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 8) {
            LeadingTextField(text: $search, placeholder: placeholder)
                .appFieldStyle(search: true)
                .accessibilityLabel(placeholder)
                .frame(maxWidth: .infinity)
            Button {
                showsFilters.toggle()
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(active ? theme.link : theme.text)
                    .frame(width: 32, height: AppControl.height)
                    .controlSurface(active || showsFilters ? .selected : .standard)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(filter)
            .help(filter)
            .popover(isPresented: $showsFilters, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(options) { option in
                        Button {
                            selection = option
                            showsFilters = false
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark").foregroundStyle(theme.link)
                                    .opacity(selection == option ? 1 : 0)
                                Text(option[keyPath: title])
                            }.padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                                .selectionSurface(selection == option)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(selection == option ? .isSelected : [])
                    }
                }.fixedSize().padding(8).background(theme.panel.ignoresSafeArea())
            }
            actions
                .labelStyle(.iconOnly)
                .buttonStyle(WorkspaceButton(compact: true))
        }
        .font(.body)
        .padding(14)
    }
}

struct AppBadge: View {
    @Environment(\.workspaceTheme) private var theme
    let name: String
    var size: CGFloat = 34
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Text(String(name.prefix(1)).uppercased()).font(
                    .system(size: size * 0.44, weight: .semibold, design: .rounded)
                )
                .foregroundStyle(theme.link)
                .frame(width: size * 0.86, height: size * 0.86)
                .background(
                    theme.accent.opacity(0.11),
                    in: RoundedRectangle(cornerRadius: size * 0.22))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: name) {
            image = nil
            guard !name.isEmpty, !name.contains("/") else { return }
            let value = await AppIcons.shared.image(for: name)
            if !Task.isCancelled { image = value }
        }
    }
}

private actor AppIcons {
    static let shared = AppIcons()
    private let icons = NSCache<NSString, NSImage>()
    private var missing = Set<String>()

    func image(for name: String) -> NSImage? {
        if let value = icons.object(forKey: name as NSString) { return value }
        guard !Task.isCancelled, !missing.contains(name) else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for folder in [
            "/Applications", "/System/Applications", "/System/Applications/Utilities",
            home + "/Applications"
        ] {
            let path = folder + "/" + name + ".app"
            if FileManager.default.fileExists(atPath: path) {
                let image = NSWorkspace.shared.icon(forFile: path)
                icons.countLimit = 100
                icons.setObject(image, forKey: name as NSString)
                return image
            }
        }
        if missing.count > 1000 { missing.removeAll() }
        missing.insert(name)
        return nil
    }
}

struct VolumeSummary: View {
    @Environment(\.workspaceTheme) private var theme
    let volume: SettingsModel.StorageVolume
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.bottom, 5)
            Label(volume.name, systemImage: "internaldrive").font(.callout.weight(.medium))
                .lineLimit(1)
            ProgressView(
                value: Double(max(0, volume.total - volume.free)), total: Double(volume.total)
            )
            .progressViewStyle(.linear)
            .accessibilityLabel(volume.name)
            Text(L10n.string("disk.free", Int64(volume.free).formatted(.byteCount(style: .file))))
                .foregroundStyle(theme.muted).font(.caption)
        }.padding(18)
    }
}

struct DetailMetric: View {
    @Environment(\.workspaceTheme) private var theme
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(theme.muted)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DetailMetrics: View {
    let bytes: Int?
    let paths: Int
    let exclusions: Int
    var body: some View {
        VStack(spacing: 15) {
            Divider()
            HStack(spacing: 14) {
                DetailMetric(
                    title: L10n.string("backup.table.size"),
                    value: bytes.map { "≈ " + Int64($0).formatted(.byteCount(style: .file)) } ?? "…"
                )
                Divider()
                DetailMetric(title: L10n.string("applications.paths.title"), value: String(paths))
                Divider()
                DetailMetric(
                    title: L10n.string("applications.exclusions.title"), value: String(exclusions))
            }.fixedSize(horizontal: false, vertical: true)
            Divider()
        }
    }
}

/// Keep native section semantics, with the same margins in editors and preferences.
struct WorkspaceForm<Content: View>: View {
    @Environment(\.workspaceTheme) private var theme
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(sections: content) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        section.header.font(.headline).foregroundStyle(theme.text)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(section.content) { row in
                                if row.id != section.content.first?.id { Divider() }
                                row.frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 12)
                            }
                        }.padding(.horizontal, 16).workspaceSurface()
                        section.footer
                    }
                }
            }.padding(AppControl.formInset)
        }
    }
}

struct WorkspaceRail: View {
    @Environment(\.workspaceTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        theme.sidebar.opacity(reduceTransparency ? 1 : 0.74)
            .background(
                LinearGradient(
                    colors: [theme.link.opacity(0.19), theme.sidebar],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .background(.ultraThinMaterial)
            .ignoresSafeArea()
    }
}

/// Both browsers share the preferred width. Narrow windows only clamp the displayed value.
struct WorkspaceSplit<Browser: View, Detail: View>: View {
    @Environment(\.workspaceTheme) private var theme
    @ViewBuilder let browser: Browser
    @ViewBuilder let detail: Detail
    @AppStorage("workspace.browserWidth") private var savedWidth = 392.0
    @GestureState private var translation: CGFloat?
    @State private var hovering = false

    var body: some View {
        GeometryReader { geometry in
            let maximum = max(300, geometry.size.width - 361)
            let base = min(max(savedWidth, 300), maximum)
            let width = min(max(base + (translation ?? 0), 300), maximum)
            HStack(spacing: 0) {
                browser.frame(width: width).frame(maxHeight: .infinity).background(theme.panel)
                theme.edge.frame(width: 1)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(alignment: .leading) {
                Rectangle().fill(hovering || translation != nil ? theme.link : Color.clear)
                    .frame(width: 2).padding(.horizontal, 4).contentShape(Rectangle())
                    .onHover { inside in
                        hovering = inside
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .onDisappear {
                        if hovering {
                            NSCursor.pop()
                            hovering = false
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .updating($translation) { value, state, _ in
                                state = value.translation.width
                            }
                            .onEnded {
                                savedWidth = min(max(base + $0.translation.width, 300), maximum)
                            }
                    )
                    .onTapGesture(count: 2) { savedWidth = 392 }
                    .accessibilityElement()
                    .accessibilityIdentifier("workspace.divider")
                    .accessibilityLabel(Text(L10n.string("workspace.listWidth")))
                    .accessibilityValue(Text(Int(width), format: .number))
                    .accessibilityAdjustableAction { direction in
                        savedWidth = min(
                            max(base + (direction == .increment ? 20 : -20), 300), maximum)
                    }
                    .offset(x: width - 4.5)
            }
        }.frame(minWidth: 661)
    }
}

struct BrowserFooter: View {
    @Environment(\.workspaceTheme) private var theme
    let title: String
    let enabled: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Label(String(enabled), systemImage: "checkmark.square")
                .help(L10n.string("filter.applications.enabled"))
                .accessibilityLabel(
                    L10n.string("filter.applications.enabled") + " · " + String(enabled))
        }.font(.callout).foregroundStyle(theme.muted).padding(14)
    }
}
