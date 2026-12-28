import Foundation

/// The model of the creation of an application.
@Observable
@MainActor
final class ApplicationCreatorModel: Identifiable {
    /// The identifier of the model.
    let id: UUID = UUID()

    /// Preserve the user's text while they type through a library identifier.
    var name: String {
        get { manualIdentifier ?? identifier }
        set {
            manualIdentifier = Self.clean(name: newValue)
            updateIdentifier()
        }
    }

    private var manualIdentifier: String?
    /// The actual filename stem, also shown in the warning for a library match.
    private var identifier: String = ""
    private var existing: Set<String> = []
    private var library: [String: String] = [:]
    private var libraryIDsByTitle: [String: String] = [:]

    var displayName: String = "" {
        didSet {
            if manualIdentifier == "" { manualIdentifier = nil }
            updateIdentifier()
        }
    }

    /// The problems of the creation.
    private(set) var issues: [ValidationIssue] = []

    /// The directory where the config files of the user are.
    let directory: URL

    /// The application that is copied, when the creation is a copy.
    let source: MackeepApplication?

    /// Create the model.
    ///
    /// - Parameters:
    ///   - directory: The directory where the config files of the user are.
    ///   - source: The application that is copied, when the creation is a
    ///     copy of an existing application.
    init(directory: URL, source: MackeepApplication? = nil) {
        self.directory = directory
        self.source = source
    }

    /// Clean an identifier.
    ///
    /// Only the lowercase Latin letters, the digits, the dash and the
    /// underscore are kept, the uppercase letters are lowered.
    ///
    /// - Parameter name: The identifier that is written.
    /// - Returns: The identifier, cleaned.
    static func clean(name: String) -> String {
        let lowered: String = name.lowercased()
        return String(
            lowered.filter { character in
                character.isASCII
                    && (character.isLetter
                        || character.isNumber
                        || character == "-"
                        || character == "_")
            }
        )
    }

    private static func suggestedName(_ title: String) -> String {
        guard !title.isEmpty else { return "" }
        let latin = title.applyingTransform(.toLatin, reverse: false) ?? title
        let words = latin.folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isASCII || !($0.isLetter || $0.isNumber || $0 == "_") }
        let result = words.joined(separator: "-").lowercased()
        return result.isEmpty ? "app" : result
    }

    var canCreate: Bool {
        !identifier.isEmpty && issues.allSatisfy { $0.severity != .error }
    }

    /// Refresh suggestions when the local or downloadable catalog changes.
    func validate(existing: Set<String>, library: [String: String] = [:]) {
        self.existing = Set(existing.map { $0.lowercased() })
        self.library = library
        libraryIDsByTitle = Dictionary(
            library.map { ($0.value.lowercased(), $0.key) }, uniquingKeysWith: min)
        updateIdentifier()
    }

    private func updateIdentifier() {
        let title = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        issues = []
        if let source, manualIdentifier == nil {
            identifier = availableIdentifier(Self.clean(name: source.name) + "-copy")
            return
        }
        let original = libraryIDsByTitle[title.lowercased()]
        let base = manualIdentifier ?? original.map(Self.clean) ?? Self.suggestedName(title)
        identifier = base
        guard !base.isEmpty else {
            if manualIdentifier != nil {
                issues = [
                    ValidationIssue(
                        severity: .error, message: L10n.string("editor.validation.identifier"))
                ]
            }
            return
        }
        if let manualIdentifier, existing.contains(manualIdentifier) {
            issues = [
                ValidationIssue(
                    severity: .error, message: L10n.string("editor.validation.exists", base))
            ]
            return
        }
        let suggestedFromLibrary = manualIdentifier == nil && original != nil
        if suggestedFromLibrary || existing.contains(base) || library[base] != nil {
            identifier = availableIdentifier(base.hasSuffix("-custom") ? base : "\(base)-custom")
        }
        if let match = library[base] ?? original.flatMap({ library[$0] }) {
            issues = [
                ValidationIssue(
                    severity: .warning,
                    message: L10n.string("editor.create.libraryMatch", match, identifier))
            ]
        }
    }

    private func availableIdentifier(_ base: String) -> String {
        var candidate = base
        var suffix = 2
        while existing.contains(candidate) || library[candidate] != nil {
            candidate = "\(base)-\(suffix)"
            suffix += 1
        }
        return candidate
    }

    /// Create the config file of the application.
    ///
    /// When the application is a copy of another one, the config file of
    /// the other one is copied, with the new name.
    ///
    /// - Returns: The identifier of the application.
    @discardableResult
    func create() throws -> String {
        guard canCreate else { throw CocoaError(.fileWriteInvalidFileName) }
        var document =
            try source.map { try INIFile.load(from: URL(fileURLWithPath: $0.cfgPath)) }
            ?? INIDocument()
        document.setValue(
            displayName.isEmpty ? name : displayName,
            forKey: "name", inSection: "application")
        if source == nil { document.ensureSection(EditorSection.configurationFiles.rawValue) }
        try INIFile.save(
            document, to: directory.appendingPathComponent("\(identifier).cfg"),
            backup: false, replaceExisting: false)
        return identifier
    }
}
