import Foundation

/// The engines of the storage of Mackeep.
enum StorageEngine: String, CaseIterable, Identifiable, Codable {
    /// No storage is selected on a fresh installation.
    case unconfigured

    /// The Dropbox folder of the home directory.
    case dropbox

    /// The Google Drive folder.
    case googleDrive = "google_drive"

    /// The iCloud folder.
    case iCloud = "icloud"

    /// A folder of the home directory.
    case fileSystem = "file_system"

    var id: String { rawValue }

    /// The title of the engine.
    var title: String {
        switch self {
        case .unconfigured:
            return L10n.string("settings.storage.unconfigured")
        case .dropbox:
            return L10n.string("settings.storage.dropbox")
        case .googleDrive:
            return L10n.string("settings.storage.googleDrive")
        case .iCloud:
            return L10n.string("settings.storage.iCloud")
        case .fileSystem:
            return L10n.string("settings.storage.fileSystem")
        }
    }
}

extension SettingsModel {
    struct StorageVolume: Sendable {
        let name: String
        let total: Int
        let free: Int
        static func inspect(_ path: String) -> (Bool, StorageVolume?) {
            let manager = FileManager.default
            var folder: ObjCBool = false
            guard manager.fileExists(atPath: path, isDirectory: &folder), folder.boolValue,
                manager.isWritableFile(atPath: path)
            else { return (false, nil) }
            let url = URL(fileURLWithPath: path)
            guard
                let values = try? url.resourceValues(forKeys: [
                    .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeNameKey
                ]),
                let total = values.volumeTotalCapacity, total > 0,
                let free = values.volumeAvailableCapacity
            else { return (true, nil) }
            return (
                true,
                StorageVolume(
                    name: values.volumeName ?? url.lastPathComponent,
                    total: total, free: free)
            )
        }
    }
}
