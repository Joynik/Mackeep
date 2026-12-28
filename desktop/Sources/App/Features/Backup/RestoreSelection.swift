import Foundation

struct RestoreStart: Identifiable {
    let id = UUID()
    var owner: String?
}

struct RestoreCatalog: Decodable, Sendable {
    let items: [RestoreItem]
    let unavailable: [String]
}

struct RestoreItem: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let files: [RestoreFile]

    var isProject: Bool { id.hasPrefix("project:") }
}

struct RestoreFile: Decodable, Sendable {
    let path: String
    let size: Int
    let directory: Bool
}

/// Send backup-relative leaf keys, never an arbitrary source or local target path.
struct RestoreRequest: Encodable, Equatable, Sendable {
    enum Policy: String, Codable, CaseIterable {
        case replace, missing, ask
    }

    let files: [String: [String]]
    let policy: Policy
    var destination: String?
    var decisions: [String: Bool] = [:]
    var confirmation: String?

    func encoded(for config: MackeepConfig, archive: String?, path: String) throws -> Data {
        guard config.supportsSelectiveRestore == true, !files.isEmpty,
            (config.versionsEnabled == true) == (archive != nil)
        else {
            throw MackeepCommandError.invalidAnswer(
                path: path, message: L10n.string("backup.restore.changed"))
        }
        return try JSONEncoder().encode(self)
    }
}

struct RestoreTree {
    struct Key: Hashable {
        let owner: String
        let path: String
    }

    struct Node: Identifiable {
        let id: Key
        let title: String
        let bytes: Int
        let leaves: Set<Key>
        let children: [Node]
        let folder: Bool

        func matching(_ query: String) -> Node? {
            if query.isEmpty { return self }
            let fields = [title, id.path, id.owner]
            if fields.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                return self
            }
            let matches = children.compactMap { $0.matching(query) }
            guard !matches.isEmpty else { return nil }
            return Node(id: id, title: title, children: matches)
        }

        init(id: Key, title: String, children: [Node]) {
            self.id = id
            self.title = title
            self.children = children
            folder = true
            bytes = children.reduce(0) { $0 + $1.bytes }
            leaves = Set(children.flatMap(\.leaves))
        }

        init(owner: String, title: String, file: RestoreFile) {
            id = Key(owner: owner, path: file.path)
            self.title = title
            children = []
            bytes = file.size
            leaves = [id]
            folder = file.directory
        }
    }

    let roots: [Node]
    let sizes: [Key: Int]

    init(items: [RestoreItem]) {
        var sizes: [Key: Int] = [:]
        roots = items.map { item in
            var tree: [String: [Node]] = [:]
            var folders: Set<String> = []
            for file in item.files {
                let components = file.path.split(separator: "/")
                let parts = components.dropFirst(item.isProject ? 2 : 0)
                var parent = ""
                for part in parts.dropLast() {
                    parent += "/" + part
                    folders.insert(parent)
                }
                let leaf = Node(
                    owner: item.id, title: parts.last.map(String.init) ?? item.title, file: file)
                tree[parent, default: []].append(leaf)
                sizes[leaf.id] = file.size
            }
            func sortedChildren(_ path: String) -> [Node] {
                (tree[path] ?? []).sorted {
                    $0.title.localizedStandardCompare($1.title) == .orderedAscending
                }
            }
            for folder in folders.sorted(by: >) {
                guard let slash = folder.lastIndex(of: "/") else { continue }
                let title = String(folder[folder.index(after: slash)...])
                let node = Node(
                    id: Key(owner: item.id, path: folder), title: title,
                    children: sortedChildren(folder))
                tree[String(folder[..<slash]), default: []].append(node)
            }
            return Node(
                id: Key(owner: item.id, path: ""), title: item.title, children: sortedChildren(""))
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        self.sizes = sizes
    }
}

struct RestoreDraft {
    enum Category { case all, applications, projects }

    var category = Category.all {
        didSet {
            guard category != oldValue else { return }
            selected = []
            expanded = []
            decisions = [:]
            query = ""
        }
    }
    var tree = RestoreTree(items: [])
    private var preferredOwner: String?
    var selected: Set<RestoreTree.Key> = []
    var expanded: Set<RestoreTree.Key> = []
    var query = ""
    var policy = RestoreRequest.Policy.replace
    var alternate = false
    var folder = ""
    var decisions: [String: Bool] = [:]

    var visible: [RestoreTree.Node] {
        var roots = tree.roots
        if let index = roots.firstIndex(where: { $0.id.owner == preferredOwner }) {
            roots.insert(roots.remove(at: index), at: 0)
        }
        return roots.compactMap { node in
            let project = node.id.owner.hasPrefix("project:")
            guard category == .all || (category == .projects) == project else { return nil }
            return node.matching(query.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func rows(_ nodes: [RestoreTree.Node]) -> [(node: RestoreTree.Node, depth: Int)] {
        var result: [(RestoreTree.Node, Int)] = []
        func append(_ nodes: [RestoreTree.Node], depth: Int) {
            for node in nodes {
                result.append((node, depth))
                if !query.isEmpty || expanded.contains(node.id) {
                    append(node.children, depth: depth + 1)
                }
            }
        }
        append(nodes, depth: 0)
        return result
    }

    mutating func load(_ tree: RestoreTree, owner: String?) {
        self.tree = tree
        preferredOwner = owner
        query = ""
        decisions = [:]
        expanded = []
        selected = []
        if let owner {
            category = owner.hasPrefix("project:") ? .projects : .applications
            if let node = tree.roots.first(where: { $0.id.owner == owner }) {
                expanded.insert(node.id)
                selected = node.leaves
            }
        }
    }

    mutating func toggle(_ leaves: Set<RestoreTree.Key>) {
        if leaves.isSubset(of: selected) {
            selected.subtract(leaves)
        } else {
            selected.formUnion(leaves)
        }
    }

    var request: RestoreRequest {
        let grouped = Dictionary(grouping: selected, by: \.owner)
        return RestoreRequest(
            files: grouped.mapValues { $0.map(\.path).sorted() }, policy: policy,
            destination: alternate ? folder : nil, decisions: decisions)
    }
}

extension BackupModel {
    func selectArchive(
        _ requested: String?, config: MackeepConfig, command: MackeepCommand,
        arguments: inout [String]
    ) async throws {
        archiveNames = config.archives ?? []
        archive = nil
        guard config.versionsEnabled == true else { return }
        let selected =
            requested ?? (config.cloudArchives == true ? archiveNames.first : nil) ?? "current"
        archive = selected
        try await command.prepareArchive(selected)
        arguments.append("--archive=" + selected)
    }

    /// Read a single pinned snapshot without touching the persistent selection.
    func restoreCatalog(archive requested: String?) async throws -> RestoreCatalog {
        guard var command, !isRunning else { throw CancellationError() }
        let token = CommandCancellation()
        cancellation = token
        command.cancellation = token
        beginOperation()
        defer { finishOperation() }
        canCancel = true
        isStopping = false
        presentedError = nil
        resetResults(command: "restore", preview: true)
        plannedCommand = nil
        try await prepare()
        try Task.checkCancellation()
        let config = try await Task.detached {
            try command.runJSON(["--json", "config"], as: MackeepConfig.self)
        }.value
        guard config.supportsSelectiveRestore == true else {
            throw MackeepCommandError.invalidAnswer(
                path: command.path, message: L10n.string("restore.update"))
        }
        var arguments = ["--json", "restore", "--selection", "--dry-run"]
        try await selectArchive(requested, config: config, command: command, arguments: &arguments)
        try Task.checkCancellation()
        command.input = try JSONEncoder().encode(["catalog": true])
        return try await Task.detached(priority: .userInitiated) {
            try command.runJSON(arguments, as: RestoreCatalog.self)
        }.value
    }
}
