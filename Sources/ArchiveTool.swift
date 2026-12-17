import Foundation

enum ArchiveTool {
    struct Declaration: Codable, Equatable {
        var accepts: [String] = []
        var acsm = false
    }

    static func list(_ archive: URL, plugins: URL) throws -> [FoundPlugin] {
        try job(["action": "inspect", "name": archive.lastPathComponent], input: archive, plugins: plugins) { out in
            try JSONDecoder().decode([FoundPlugin].self, from: Data(contentsOf: out.appendingPathComponent("result.json")))
        }
    }

    static func extract(_ archive: URL, id: String, plugins: URL, to out: URL) throws {
        try job(["action": "extract", "name": archive.lastPathComponent, "id": id], input: archive, plugins: plugins) { folder in
            try? FileManager.default.removeItem(at: out)
            try FileManager.default.moveItem(at: folder.appendingPathComponent("plugin.zip"), to: out)
        }
    }

    static func declare(_ zips: [String], plugins: URL) throws -> [String: Declaration] {
        try job(["action": "declare", "zips": zips], input: nil, plugins: plugins) { out in
            try JSONDecoder().decode([String: Declaration].self, from: Data(contentsOf: out.appendingPathComponent("result.json")))
        }
    }

    private static func job<T>(_ spec: [String: Any], input: URL?, plugins: URL, collect: (URL) throws -> T) throws -> T {
        try CalibreVM.archive(spec, input: input, plugins: plugins, collect: collect)
    }
}
