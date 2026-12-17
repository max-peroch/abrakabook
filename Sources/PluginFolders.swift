import Foundation

enum PluginFolders {
    static let support = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Abrakabook", isDirectory: true)

    static var calibreConfig: URL {
        let url = support.appendingPathComponent("calibre-config", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
