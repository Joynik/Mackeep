import SwiftUI
import XCTest

@testable import MackeepDesktop

@MainActor
final class WorkspaceDesignTests: XCTestCase {
    func testControlsShareRowMetrics() {
        func height(_ view: some View) -> CGFloat {
            NSHostingView(rootView: view.appControlSize()).fittingSize.height
        }
        let field = height(LeadingTextField(text: .constant("")).appFieldStyle())
        XCTAssertEqual(field, 28, accuracy: 0.5)
        XCTAssertEqual(
            height(Button("Save") {}.buttonStyle(WorkspaceButton(primary: true))), 32, accuracy: 0.5
        )
        XCTAssertEqual(
            height(FolderField(path: .constant(""), title: "Root", choose: "Choose")), field,
            accuracy: 0.5)
        XCTAssertEqual(
            height(WorkspaceSegments(second: .constant(true), titles: ("A", "B"))), field,
            accuracy: 0.5)
    }

    func testEditorActionsFitMinimumWindow() {
        let actions = WorkspaceActionBar {
            Button(L10n.string("editor.undo")) {}
            EditorSaveButtons(canSave: true) { _ in }
        }.workspaceCanvas().appControlSize()
        let size = NSHostingView(rootView: actions).fittingSize
        XCTAssertLessThan(size.width, 720 - 160)
        XCTAssertEqual(
            size.height, AppControl.actionHeight + 2 * AppControl.barInset, accuracy: 0.5)
    }

    func testLocalRemovalIsNotStaleBackupData() {
        let row = MackeepAction(
            app: "Test", action: "remove_local", src: "A", dst: "B", sizeBytes: nil, reason: nil,
            wouldOverwrite: nil, willRemove: true)
        XCTAssertFalse(BackupModel.PlanFilter.stale.matches(row))
        XCTAssertTrue(BackupModel.PlanFilter.localRemoval.matches(row))
        let status = ActionPresentation(
            row, preview: true, restore: true, overwrite: false, theme: WorkspacePalette.grey.colors
        )
        XCTAssertEqual(status.symbol, "trash.fill")
        XCTAssertEqual(status.color, WorkspacePalette.grey.colors.destructive)
    }

    func testFieldBoundaries() {
        for palette in WorkspacePalette.allCases {
            let color = palette.colors
            XCTAssertGreaterThanOrEqual(contrast(color.outline, color.input), 3, palette.rawValue)
            XCTAssertGreaterThanOrEqual(contrast(color.outline, color.soft), 3, palette.rawValue)
        }
    }

    func testStatusContrast() {
        for palette in WorkspacePalette.allCases {
            let colors = palette.colors
            for ink in [
                colors.warning, colors.success, colors.destructive, colors.muted, colors.link
            ] {
                for background in [colors.canvas, colors.panel, colors.soft] {
                    XCTAssertGreaterThanOrEqual(contrast(ink, background), 4.5, palette.rawValue)
                }
                if palette == .grey {
                    let rgb = ink.resolve(in: EnvironmentValues())
                    XCTAssertEqual(rgb.red, rgb.blue, accuracy: 0.001)
                    XCTAssertEqual(rgb.red, rgb.green, accuracy: 0.001)
                }
            }
        }
    }

    func testArchiveLabelsDisambiguateTimestampsAndSuffixes() throws {
        let names = ["2111111", "3222222", "4111111"].map {
            "mackeep-20261224T213500000000Z-\($0).tar.gz"
        }
        let locale = Locale(identifier: "ru")
        let labels = ArchivePicker.labels(Array(names.prefix(2)), locale: locale)
        XCTAssertTrue(try XCTUnwrap(labels[names[0]]).hasSuffix("111111"))
        XCTAssertTrue(try XCTUnwrap(labels[names[1]]).hasSuffix("222222"))
        XCTAssertEqual(Set(ArchivePicker.labels(names, locale: locale).values).count, 3)
        XCTAssertEqual(ArchivePicker.labels(["bad"], locale: locale)["bad"], "bad")
    }

    func testTruncatedRestoreUsesCompleteCountsOrShowsUnavailable() throws {
        let model = BackupModel(command: nil)
        model.resetResults(command: "restore", preview: true)
        let data = Data(
            """
            {"schema_version":4, "actions":[{"app":"Test","action":"copy","src":"A","dst":"B"}],
            "summary":{"apps":["Test"],"actions":{"copy":3,"conflict":1,"remove_local":2},
            "total_actions":6,"total_bytes":9,"truncated":true,"limit":1,
            "restore_totals":{"new":2,"replace":1,"skip":0,"remove":2}}}
            """.utf8)
        model.plan = try JSONDecoder().decode(MackeepPlan.self, from: data)
        XCTAssertEqual(
            model.restoreTotals(for: model.reportActions),
            RestoreTotals(new: 2, replace: 1, remove: 2))
        let legacy = try XCTUnwrap(String(data: data, encoding: .utf8)).replacingOccurrences(
            of: "restore_totals", with: "unknown")
        model.plan = try JSONDecoder().decode(MackeepPlan.self, from: Data(legacy.utf8))
        XCTAssertNil(model.restoreTotals(for: model.reportActions))
        XCTAssertTrue(model.availableFilters.contains(.localRemoval))
        XCTAssertFalse(model.availableFilters.contains(.stale))
    }

    func testLongSettingTitleWrapsWithinRow() throws {
        let title = try XCTUnwrap(
            LocalizationTests.catalog.strings["settings.security.externalPaths"]?.localizations[
                "de"]?.stringUnit.value)
        let row = WorkspaceToggle(title: title, isOn: .constant(false)).frame(width: 170)
        let size = NSHostingView(rootView: row).fittingSize
        XCTAssertEqual(size.width, 170, accuracy: 0.5)
        XCTAssertGreaterThan(size.height, AppControl.height)
    }

    private func creatorFields(in host: NSView) -> [NSTextField] {
        func fields(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField, field.isEditable { return [field] }
            return view.subviews.flatMap { fields($0) }
        }
        return fields(host).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
    }

    func testCreatorSuggestsLibraryVariantAndKeepsManualEdits() async throws {
        let model = ApplicationCreatorModel(directory: FileManager.default.temporaryDirectory)
        let view = ApplicationCreatorView(
            model: model, existing: ["vim-custom"], library: ["vim": "Vim"], onCreate: { _ in })
        let host = NSHostingView(rootView: view)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 360),
            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.contentView = host
        defer { panel.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let inputs = creatorFields(in: host)
        let title = try XCTUnwrap(inputs.first)
        let identifier = try XCTUnwrap(inputs.last)
        func enter(_ value: String, in field: NSTextField) throws {
            XCTAssertTrue(panel.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(value, replacementRange: editor.selectedRange())
        }
        try enter("Vim", in: title)
        try await waitUntil("Show the available identifier") {
            host.layoutSubtreeIfNeeded()
            return identifier.stringValue == "vim-custom-2"
        }
        XCTAssertTrue(model.canCreate)
        try enter("my-vim", in: identifier)
        try enter("Personal editor", in: title)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.displayName, "Personal editor")
        XCTAssertEqual(identifier.stringValue, "my-vim")
        XCTAssertEqual(model.name, "my-vim")
    }

    func testCreatorTabOrder() throws {
        let model = ApplicationCreatorModel(directory: EditorPath.homeDirectory)
        let view = ApplicationCreatorView(model: model, existing: [], onCreate: { _ in })
        let host = NSHostingView(rootView: view)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 360),
            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.contentView = host
        defer { panel.contentView = nil }
        host.layoutSubtreeIfNeeded()
        panel.recalculateKeyViewLoop()
        let inputs = creatorFields(in: host)
        XCTAssertEqual(inputs.count, 2)
        let name = try XCTUnwrap(inputs.first)
        let identifier = try XCTUnwrap(inputs.last)
        XCTAssertTrue(panel.makeFirstResponder(name))
        XCTAssertTrue(name.nextValidKeyView === identifier)
        try XCTUnwrap(name.currentEditor()).insertTab(nil)
        XCTAssertNotNil(identifier.currentEditor())
        XCTAssertNil(name.currentEditor())
    }

    func testOpenPanelFollowsPaletteChanges() async throws {
        let suite = "workspace.design." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(defaults: defaults, discover: false)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.borderless], backing: .buffered, defer: false)
        let sample = PaletteSample()
        let host = NSHostingView(rootView: PaletteHarness(environment: environment, sample: sample))
        panel.contentView = host
        defer { panel.contentView = nil }
        for palette in WorkspacePalette.allCases {
            if palette.isDark {
                environment.darkPalette = palette
            } else {
                environment.lightPalette = palette
            }
            environment.appearance = palette.isDark ? .dark : .light
            try await waitUntil(palette.rawValue, timeout: .seconds(2)) {
                host.layoutSubtreeIfNeeded()
                return sample.canvas == palette.colors.canvas && sample.link == palette.colors.link
            }
        }
    }

    private func contrast(_ first: Color, _ second: Color) -> Double {
        func value(_ color: Color) -> Double {
            let color = color.resolve(in: EnvironmentValues())
            return 0.2126 * Double(color.linearRed) + 0.7152 * Double(color.linearGreen) + 0.0722
                * Double(color.linearBlue) + 0.05
        }
        let firstValue = value(first)
        let secondValue = value(second)
        return max(firstValue, secondValue) / min(firstValue, secondValue)
    }
}

@MainActor
private final class PaletteSample {
    var canvas: Color?
    var link: Color?
}

private struct PaletteHarness: View {
    let environment: AppEnvironment
    let sample: PaletteSample
    var body: some View {
        PaletteReader(sample: sample).workspaceCanvas().workspaceAppearance(environment)
            .environment(\.colorScheme, environment.appearance.colorScheme ?? .light)
    }
}

private struct PaletteReader: NSViewRepresentable {
    @Environment(\.workspaceTheme) private var theme
    let sample: PaletteSample
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ nsView: NSView, context: Context) {
        sample.canvas = theme.canvas
        sample.link = theme.link
    }
}
