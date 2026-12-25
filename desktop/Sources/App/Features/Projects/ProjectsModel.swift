import Foundation

/// A definition independent from the application catalog.
struct MackeepProject: Codable, Equatable, Identifiable, Sendable {
    var schemaVersion = MackeepSchema.version
    var id = UUID().uuidString.lowercased()
    var name = ""
    var root = ""
    var files: [String] = []
    var exclude: [String] = []
    var enabled = true

    var templates: [String]?
    var effectiveFiles: [String]?
    var effectiveExclude: [String]?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case id, name, root, files, exclude, enabled, templates, effectiveFiles, effectiveExclude
    }
}

struct ProjectTemplate: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString.lowercased()
    var name = ""
    var files: [String] = []
    var exclude: [String] = []
    var enabled = true
    var projects: [String]?
}

private struct ProjectCatalog: Decodable, Sendable {
    let projects: [MackeepProject]
    let templates: [ProjectTemplate]
}

/// Persist project changes through the same CLI used for backup operations.
@Observable
@MainActor
final class ProjectsModel {
    enum Filter: String, CaseIterable, Identifiable {
        case all, enabled, disabled
        var id: String { rawValue }
        var title: String { L10n.string("projects.filter.\(rawValue)") }
    }

    private(set) var projects: [MackeepProject] = []
    private(set) var templates: [ProjectTemplate] = []
    private(set) var isWorking = false
    var editingTemplate = false
    var editingProject = false
    var selection: String?
    var search = ""
    var filter: Filter = .all
    var presentedError: AppError?
    private let command: MackeepCommand?
    private var hasLoaded = false
    private var refreshID: UUID?

    init(command: MackeepCommand?) { self.command = command }

    var visibleProjects: [MackeepProject] {
        projects.filter { project in
            (search.isEmpty || project.name.localizedCaseInsensitiveContains(search)
                || project.root.localizedCaseInsensitiveContains(search))
                && (filter == .all || project.enabled == (filter == .enabled))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var selectedProject: MackeepProject? { projects.first { $0.id == selection } }

    func loadIfNeeded() async {
        if !hasLoaded { await load() }
    }

    func load() async {
        guard let command, !isWorking, refreshID == nil else { return }
        let request = UUID()
        refreshID = request
        isWorking = !hasLoaded
        defer {
            if refreshID == request {
                refreshID = nil
                isWorking = false
            }
        }
        do {
            let updated = try await Self.run(command, ["projects", "list"])
            guard refreshID == request else { return }
            apply(updated)
            if selectedProject == nil { selection = visibleProjects.first?.id }
            hasLoaded = true
        } catch {
            if refreshID == request { present(error) }
        }
    }

    func recoveryConfig() async throws -> MackeepConfig {
        guard let command else { throw CocoaError(.fileReadNoSuchFile) }
        return try await Task.detached {
            try command.runJSON(["--json", "config"], as: MackeepConfig.self)
        }.value
    }

    func recover(version: String, mappings: [MackeepProject]?) async throws -> [MackeepProject] {
        guard let command, !isWorking else { throw CocoaError(.fileReadUnknown) }
        refreshID = nil
        isWorking = true
        defer { isWorking = false }
        let catalog = try await Task.detached {
            var args = ["--json", "projects", "recover", "--archive=" + version]
            if let mappings {
                let roots = Dictionary(uniqueKeysWithValues: mappings.map { ($0.id, $0.root) })
                let data = try JSONEncoder().encode(roots)
                guard let json = String(data: data, encoding: .utf8) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                args.append("--project-data=" + json)
            }
            return try command.runJSON(args, as: ProjectCatalog.self)
        }.value
        if mappings != nil {
            apply(catalog)
            hasLoaded = true
            selection = visibleProjects.first?.id
        }
        return catalog.projects
    }

    func save(_ project: MackeepProject) async -> Bool {
        do {
            var project = project
            project.effectiveFiles = nil
            project.effectiveExclude = nil
            let data = try JSONEncoder().encode(project)
            guard let json = String(data: data, encoding: .utf8) else { return false }
            let saved = await perform(["projects", "save", "--project-data=\(json)"])
            if saved { selection = project.id }
            return saved
        } catch {
            present(error)
            return false
        }
    }

    func members(of id: String) -> [String] {
        projects.filter { $0.templates?.contains(id) == true }.map(\.id)
    }

    func saveTemplate(_ rule: ProjectTemplate) async -> Bool {
        do {
            let data = try JSONEncoder().encode(rule)
            guard let json = String(data: data, encoding: .utf8) else { return false }
            return await perform(["projects", "templates", "save", "--project-data=\(json)"])
        } catch {
            present(error)
            return false
        }
    }

    func deleteTemplate(_ rule: ProjectTemplate, transfer: Bool) async {
        _ = await perform([
            "projects", "templates", "delete", rule.id, transfer ? "--transfer" : "--drop"
        ])
    }

    private func apply(_ catalog: ProjectCatalog) {
        if projects != catalog.projects { projects = catalog.projects }
        templates = catalog.templates.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func delete(_ project: MackeepProject) async {
        if await perform(["projects", "delete", project.id]), selection == project.id {
            selection = nil
        }
    }

    func setEnabled(_ enabled: Bool, project: MackeepProject) async {
        var updated = project
        updated.enabled = enabled
        _ = await save(updated)
    }

    /// Local validation improves feedback; the CLI independently validates every save.
    func canSave(_ project: MackeepProject) -> Bool {
        !project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && project.root.hasPrefix("/")
            && !projects.contains {
                $0.id != project.id
                    && $0.name.caseInsensitiveCompare(
                        project.name.trimmingCharacters(in: .whitespacesAndNewlines))
                        == .orderedSame
            }
    }

    private func perform(_ arguments: [String]) async -> Bool {
        guard let command, !isWorking else { return false }
        // A pending list response must never overwrite a later edit.
        refreshID = nil
        isWorking = true
        defer { isWorking = false }
        do {
            apply(try await Self.run(command, arguments))
            hasLoaded = true
            return true
        } catch {
            present(error)
            return false
        }
    }

    private static func run(
        _ command: MackeepCommand, _ arguments: [String]
    ) async throws -> ProjectCatalog {
        try await Task.detached(priority: .userInitiated) {
            let flags = arguments[1] == "templates" ? [] : ["--catalog"]
            return try command.runJSON(["--json"] + arguments + flags, as: ProjectCatalog.self)
        }.value
    }

    private func present(_ error: Error) {
        presentedError = AppError(
            title: L10n.string("error.save.title"), message: error.localizedDescription)
    }
}
