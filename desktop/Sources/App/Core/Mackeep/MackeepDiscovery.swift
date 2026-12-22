import Foundation

enum MackeepDiscovery {
    static let bundledPath = Bundle.main.bundleURL
        .appendingPathComponent("Contents/Resources/mackeep-cli/mackeep-cli").path

    static func find(bundled: String = bundledPath) -> String? {
        isExecutable(bundled) ? bundled : nil
    }

    static func isExecutable(_ path: String, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return false
        }
        return !isDirectory.boolValue && fileManager.isExecutableFile(atPath: path)
    }
}
