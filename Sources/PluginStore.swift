import AppKit
import os
import UniformTypeIdentifiers

struct Plugin: Identifiable, Equatable {
    let url: URL
    var enabled: Bool
    var accepts: [String] = []
    var produces: [String] = []
    var id: String { url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

struct FoundPlugin: Decodable, Identifiable {
    let id: String
    let name: String
    let kind: String
    let supported: Bool
    let location: String
}

struct PluginChoice: Identifiable {
    let id = UUID()
    let archive: URL
    let found: [FoundPlugin]
}

@MainActor
final class PluginStore: ObservableObject {
    @Published private(set) var plugins: [Plugin] = []
    @Published var message: String?
    @Published private(set) var choices: [PluginChoice] = []
    @Published private(set) var installing = false

    let folder: URL
    private let defaults: UserDefaults
    private let orderKey = "pluginOrder"
    private let disabledKey = "disabledPlugins"
    private let declaredKey = "declaredTypes"
    private let installQueue = DispatchQueue(label: "Abrakabook.install")

    init(folder: URL? = nil, defaults: UserDefaults = .standard) {
        self.folder = folder ?? PluginFolders.support.appendingPathComponent("Plugins", isDirectory: true)
        self.defaults = defaults
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        reload()
    }

    var enabledPlugins: [Plugin] { plugins.filter(\.enabled) }
    var chainWarnings: [String: String] { PluginTypes.warnings(for: plugins) }

    func reload() {
        rebuild()
        declareMissing()
    }

    private func rebuild() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                options: [.skipsHiddenFiles])) ?? []
        let files = urls.filter {
            $0.pathExtension.lowercased() == "zip" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }

        let order = defaults.stringArray(forKey: orderKey) ?? []
        let disabled = Set(defaults.stringArray(forKey: disabledKey) ?? [])
        let sorted = files.sorted { a, b in
            let ia = order.firstIndex(of: a.lastPathComponent) ?? Int.max
            let ib = order.firstIndex(of: b.lastPathComponent) ?? Int.max
            if ia != ib { return ia < ib }
            return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
        }
        let known = declaredTypes()
        plugins = sorted.map { url in
            let hit = known[url.lastPathComponent].flatMap { $0.stamp == Self.stamp(url) ? $0 : nil }
            let declared = PluginTypes.declared(hit?.declaration ?? ArchiveTool.Declaration())
            return Plugin(url: url, enabled: !disabled.contains(url.lastPathComponent),
                          accepts: declared.accepts, produces: declared.produces)
        }
        save()
    }

    private struct Known: Codable { var stamp: String; var declaration: ArchiveTool.Declaration }
    private var declaring = false

    private func declaredTypes() -> [String: Known] {
        defaults.data(forKey: declaredKey).flatMap { try? JSONDecoder().decode([String: Known].self, from: $0) } ?? [:]
    }

    private nonisolated static func stamp(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        return "\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)-\(values?.fileSize ?? 0)"
    }

    private func declareMissing() {
        guard !declaring, CalibreVM.isInstalled else { return }
        let known = declaredTypes()
        let missing = plugins.map(\.url).filter { known[$0.lastPathComponent]?.stamp != Self.stamp($0) }
        guard !missing.isEmpty else { return }
        declaring = true
        let stamps = Dictionary(uniqueKeysWithValues: missing.map { ($0.lastPathComponent, Self.stamp($0)) })
        let folder = self.folder
        installQueue.async { [weak self] in
            let result = try? ArchiveTool.declare(missing.map(\.lastPathComponent), plugins: folder)
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.declaring = false
                guard let result = result else { return }
                Log.plugins.info("plugin types read in the VM: \(result.keys.sorted().joined(separator: ", "))")
                var all = self.declaredTypes()
                for (name, declaration) in result { if let stamp = stamps[name] { all[name] = Known(stamp: stamp, declaration: declaration) } }
                let present = Set(self.plugins.map(\.id))
                all = all.filter { present.contains($0.key) }
                self.defaults.set(try? JSONEncoder().encode(all), forKey: self.declaredKey)
                self.rebuild()
            }
        }
    }

    func presentInstallPanel() {
        let panel = NSOpenPanel()
        panel.title = "Install Plugin"
        panel.prompt = "Install"
        panel.message = "Choose a calibre plugin .zip (or a zip that contains one)"
        panel.allowedContentTypes = [.zip]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        NSApp.bringToFront()
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { [weak self] response in
                if response == .OK { self?.install(panel.urls) }
            }
        } else if panel.runModal() == .OK {
            install(panel.urls)
        }
    }

    func install(_ sources: [URL]) {
        installing = true
        message = nil
        let folder = self.folder
        installQueue.async { [weak self] in
            var errors: [String] = []
            var choices: [PluginChoice] = []
            for src in sources {
                Log.plugins.info("install: \(src.lastPathComponent)")
                guard src.pathExtension.lowercased() == "zip" else {
                    Log.plugins.info("install refused: \(src.lastPathComponent) is not a .zip")
                    errors.append("\(src.lastPathComponent): not a calibre plugin (a .zip)")
                    continue
                }
                do {
                    let found = try ArchiveTool.list(src, plugins: folder)
                    let runnable = found.filter(\.supported)
                    Log.plugins.info("install: \(src.lastPathComponent) holds \(found.count, privacy: .public) plugin(s), \(runnable.count, privacy: .public) runnable")
                    if runnable.isEmpty {
                        let others = found.map { "\($0.name) (\($0.kind))" }.joined(separator: ", ")
                        errors.append("\(src.lastPathComponent): no calibre File type plugin in it"
                                      + (others.isEmpty ? "" : ". Found: " + others))
                    } else if runnable.count == 1 {
                        errors += Self.add(runnable, from: src, to: folder)
                    } else {
                        choices.append(PluginChoice(archive: src, found: found))
                    }
                } catch {
                    Log.plugins.error("install failed: \(src.lastPathComponent): \(error.localizedDescription)")
                    errors.append("\(src.lastPathComponent): \(error.localizedDescription)")
                }
            }
            let (finalErrors, finalChoices) = (errors, choices)
            Task { @MainActor [weak self] in self?.finishInstall(finalErrors, finalChoices) }
        }
    }

    func install(_ ids: Set<String>, from choice: PluginChoice) {
        choices.removeAll { $0.id == choice.id }
        installing = true
        message = nil
        let folder = self.folder
        installQueue.async { [weak self] in
            let errors = Self.add(choice.found.filter { ids.contains($0.id) }, from: choice.archive, to: folder)
            Task { @MainActor [weak self] in self?.finishInstall(errors, []) }
        }
    }

    private func finishInstall(_ errors: [String], _ newChoices: [PluginChoice]) {
        installing = false
        Log.plugins.info("install done: \(errors.count, privacy: .public) error(s), \(newChoices.count, privacy: .public) archive(s) waiting for a choice")
        choices += newChoices
        message = errors.isEmpty ? nil : errors.joined(separator: "\n")
        reload()
    }

    private nonisolated static func add(_ plugins: [FoundPlugin], from archive: URL, to folder: URL) -> [String] {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("Abrakabook-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        var errors: [String] = []
        for plugin in plugins {
            do {
                let source: URL
                if plugin.id.isEmpty {
                    source = archive
                } else {
                    var safeName = plugin.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
                    if safeName.lowercased().hasSuffix(".zip") { safeName = String(safeName.dropLast(4)) }
                    let dir = tmp.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    source = dir.appendingPathComponent(safeName + ".zip")
                    try ArchiveTool.extract(archive, id: plugin.id, plugins: folder, to: source)
                }
                let destination = uniqueDestination(for: source, in: folder)
                try fm.copyItem(at: source, to: destination)
                Log.plugins.info("install: added \(destination.lastPathComponent)")
            } catch {
                Log.plugins.error("install failed: \(plugin.name): \(error.localizedDescription)")
                errors.append("\(plugin.name): \(error.localizedDescription)")
            }
        }
        return errors
    }

    func cancel(_ choice: PluginChoice) {
        choices.removeAll { $0.id == choice.id }
    }

    func remove(_ plugin: Plugin) {
        do {
            if FileManager.default.fileExists(atPath: plugin.url.path) {
                try FileManager.default.trashItem(at: plugin.url, resultingItemURL: nil)
            }
            message = nil
        } catch {
            message = "\(plugin.name): \(error.localizedDescription)"
        }
        reload()
    }

    func setEnabled(_ plugin: Plugin, _ enabled: Bool) {
        guard let i = plugins.firstIndex(of: plugin) else { return }
        plugins[i].enabled = enabled
        save()
    }

    func move(_ plugin: Plugin, by offset: Int) {
        guard let i = plugins.firstIndex(of: plugin) else { return }
        let j = i + offset
        guard plugins.indices.contains(j) else { return }
        plugins.swapAt(i, j)
        save()
    }

    private func save() {
        defaults.set(plugins.map(\.id), forKey: orderKey)
        defaults.set(plugins.filter { !$0.enabled }.map(\.id), forKey: disabledKey)
    }

    private nonisolated static func uniqueDestination(for src: URL, in folder: URL) -> URL {
        let base = src.deletingPathExtension().lastPathComponent
        let ext = src.pathExtension
        var dest = folder.appendingPathComponent(src.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return dest
    }
}

enum PluginError: LocalizedError {
    case failed(plugin: String, status: Int32, output: String)
    case archive(String)

    var errorDescription: String? {
        switch self {
        case let .archive(text): return text
        case let .failed(plugin, status, output):
            let detail = output.isEmpty ? "" : ": \(output)"
            return "\(plugin) failed (exit \(status))\(detail)"
        }
    }
}

enum PluginRunner {
    static let timeout: TimeInterval = 300

    static func run(_ plugin: Plugin, input: URL, outputDir: URL) throws {
        try requireVM { .failed(plugin: plugin.name, status: -1, output: $0) }
        try CalibreVM.run(plugin, input: input, outputDir: outputDir)
    }

    static func requireVM(_ error: (String) -> PluginError) throws {
        guard CalibreVM.isInstalled else {
            let (building, status) = VMSetupProgress.shared.value
            let state = building ? "is being set up\(status.map { " (" + $0 + ")" } ?? ""): try again when it's done"
                                 : "isn't set up: open the settings, calibre & VM tab, to retry"
            throw error("the virtual machine \(state)")
        }
    }
}
