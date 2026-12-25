import SwiftUI

struct RemovalApproval: Error, Identifiable {
    let id = UUID()
    let count: Int
    let total: Int
    let token: String

    init?(_ failure: MackeepError) {
        guard let count = failure.count, let total = failure.total, count > 0, count <= total,
            let token = failure.token,
            token.count == 64, token.allSatisfy(\.isHexDigit)
        else { return nil }
        self.count = count
        self.total = total
        self.token = token
    }
}

struct ArchivePicker: View {
    let names: [String]
    @Binding var selection: String

    @Environment(\.locale) private var locale

    var body: some View {
        if !names.isEmpty {
            let labels = Self.labels(names, locale: locale)
            LabeledContent(L10n.string("versions.title")) {
                Picker(L10n.string("versions.title"), selection: $selection) {
                    Text(L10n.string("versions.current")).tag("current")
                    ForEach(names, id: \.self) { name in
                        Text(labels[name] ?? name).tag(name)
                    }
                }.workspacePicker()
            }
        }
    }

    static func labels(_ names: [String], locale: Locale) -> [String: String] {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyyMMdd'T'HHmmss"
        let output = DateFormatter()
        output.locale = locale
        output.dateStyle = .medium
        output.timeStyle = .medium
        let groups = Dictionary(grouping: names) { name -> String in
            let stamp = String(name.dropFirst("mackeep-".count).prefix(15))
            guard name.hasPrefix("mackeep-"), name.hasSuffix(".tar.gz"),
                let date = parser.date(from: stamp), parser.string(from: date) == stamp
            else { return name }
            return output.string(from: date)
        }
        var labels: [String: String] = [:]
        for (label, group) in groups {
            let suffixes = group.map { $0.dropLast(".tar.gz".count).suffix(6) }
            let unique = Set(suffixes).count == group.count
            for (name, suffix) in zip(group, suffixes) {
                labels[name] = group.count == 1 ? label : unique ? "\(label) · \(suffix)" : name
            }
        }
        return labels
    }
}

extension MackeepCommand {
    /// Allow the cache transaction to finish even if the preview closes.
    func prepareArchive(_ name: String) async throws {
        guard name != "current" else { return }
        var preparation = self
        preparation.cancellation = nil
        _ = try await Task.detached(priority: .userInitiated) {
            try preparation.run(["--json", "versions", "prepare", name])
        }.value
    }
}
