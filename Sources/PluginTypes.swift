import Foundation

enum PluginTypes {
    struct Declared {
        var accepts: [String] = []
        var produces: [String] = []
    }

    static func declared(_ d: ArchiveTool.Declaration) -> Declared {
        Declared(accepts: d.accepts, produces: d.acsm ? ["epub", "pdf"] : [])
    }

    static func accepts(_ plugin: Plugin, _ file: URL) -> Bool {
        let isDirectory = (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        return plugin.accepts.isEmpty || isDirectory || plugin.accepts.contains(file.pathExtension.lowercased())
    }

    private struct Step {
        var takes: [String]
        var makes: [String]
        var warning: String?
    }

    private static func walk(_ plugins: [Plugin]) -> [String: Step] {
        var result: [String: Step] = [:]
        var before: (name: String, makes: [String])?
        for plugin in plugins {
            var step = Step(takes: plugin.accepts, makes: [])
            if plugin.enabled, let incoming = before, !incoming.makes.isEmpty {
                if plugin.accepts.isEmpty {
                    step.takes = incoming.makes
                } else {
                    let shared = plugin.accepts.filter { incoming.makes.contains($0) }
                    if shared.isEmpty {
                        step.warning = "Takes \(plugin.accepts.joined(separator: ", ")), but \(incoming.name) makes "
                            + "\(incoming.makes.joined(separator: ", ")): it will be skipped."
                    } else {
                        step.takes = shared
                    }
                }
            }
            step.makes = plugin.produces.isEmpty ? step.takes : plugin.produces
            if plugin.enabled { before = step.warning == nil ? (plugin.name, step.makes) : before }
            result[plugin.id] = step
        }
        return result
    }

    static func lines(for plugins: [Plugin]) -> [String: String] {
        var result: [String: String] = [:]
        for (id, step) in walk(plugins) {
            let from = step.takes.map { "." + $0 }.joined(separator: ", ")
            let to = step.makes.joined(separator: ", ")
            if !from.isEmpty || !to.isEmpty {
                result[id] = from.isEmpty ? "→ " + to : to.isEmpty ? from + " →" : from + " → " + to
            }
        }
        return result
    }

    static func warnings(for plugins: [Plugin]) -> [String: String] {
        walk(plugins).compactMapValues(\.warning)
    }
}
