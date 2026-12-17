import AppKit
import os

struct DroppedFile: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class DropStore: ObservableObject {
    @Published private(set) var files: [DroppedFile] = []
    @Published private(set) var busyCount = 0
    @Published var lastError: String?
    @Published var lastNotice: String?

    let folder: URL
    let plugins: PluginStore
    private let queue = DispatchQueue(label: "Abrakabook.drops", qos: .userInitiated)

    init(plugins: PluginStore, folder: URL? = nil) {
        self.plugins = plugins
        self.folder = folder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
    }

    func handle(_ urls: [URL]) {
        let dropped = urls
            .filter { $0.isFileURL }
            .map { (($0 as NSURL).filePathURL) ?? $0 }
        guard !dropped.isEmpty else { return }

        let pipeline = plugins.enabledPlugins
        let allowed = pipeline.first?.accepts ?? []
        let sources = allowed.isEmpty ? dropped : dropped.filter { allowed.contains($0.pathExtension.lowercased()) }
        let refused = dropped.filter { !sources.contains($0) }
        let types = allowed.map { "." + $0 }.joined(separator: ", ")
        let refusals = refused.map { "\($0.lastPathComponent): not accepted, only " + types }
        if !refused.isEmpty {
            Log.drops.info("drop refused: \(refused.map { $0.lastPathComponent }.joined(separator: ", ")) (takes \(types, privacy: .public))")
        }
        guard !sources.isEmpty else {
            lastNotice = nil
            lastError = refusals.joined(separator: "\n")
            return
        }
        busyCount += 1
        Log.drops.info("drop received: \(sources.map { $0.lastPathComponent }.joined(separator: ", ")) (\(self.busyCount, privacy: .public) running or waiting)")

        queue.async {
            var results: [URL] = []
            var errors = refusals
            var notes: [String] = []
            for src in sources {
                do {
                    results += try self.process(src, through: pipeline, notes: &notes)
                } catch {
                    errors.append("\(src.lastPathComponent): \(error.localizedDescription)")
                    Log.drops.error("\(src.path): \(error.localizedDescription)")
                }
            }
            Log.drops.info("drop done: \(results.map { $0.lastPathComponent }.joined(separator: ", ")) \(errors.isEmpty ? "" : "(with errors)", privacy: .public)")
            let (done, failures, notices) = (results, errors, notes)
            Task { @MainActor in
                self.busyCount -= 1
                self.files.insert(contentsOf: done.map { DroppedFile(url: $0) }, at: 0)
                self.lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
                self.lastNotice = notices.isEmpty ? nil : notices.joined(separator: "\n")
            }
        }
    }

    private nonisolated func process(_ src: URL, through pipeline: [Plugin], notes: inout [String]) throws -> [URL] {
        let fm = FileManager.default
        guard !pipeline.isEmpty else {
            let dest = uniqueDestination(for: src)
            try fm.copyItem(at: src, to: dest)
            return [dest]
        }

        let work = fm.temporaryDirectory
            .appendingPathComponent("Abrakabook-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: work) }

        let stage0 = work.appendingPathComponent("0", isDirectory: true)
        try fm.createDirectory(at: stage0, withIntermediateDirectories: true)
        let copy = stage0.appendingPathComponent(src.lastPathComponent)
        try fm.copyItem(at: src, to: copy)
        var inputs = [copy]

        for (i, plugin) in pipeline.enumerated() {
            let out = work.appendingPathComponent("\(i + 1)", isDirectory: true)
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            for input in inputs {
                if PluginTypes.accepts(plugin, input) {
                    try PluginRunner.run(plugin, input: input, outputDir: out)
                } else {
                    try fm.copyItem(at: input, to: out.appendingPathComponent(input.lastPathComponent))
                    let note = "\(plugin.name) only takes \(plugin.accepts.joined(separator: ", ")) files: skipped on other types"
                    if !notes.contains(note) { notes.append(note) }
                }
            }
            inputs = try fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles])
            if inputs.isEmpty { break }
        }

        return try inputs.map { file in
            let dest = uniqueDestination(for: file)
            try fm.moveItem(at: file, to: dest)
            return dest
        }
    }

    func reveal(_ file: DroppedFile) {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func clearList() {
        files.removeAll()
        lastError = nil
        lastNotice = nil
    }

    private nonisolated func uniqueDestination(for src: URL) -> URL {
        let fm = FileManager.default
        let base = src.deletingPathExtension().lastPathComponent
        let ext = src.pathExtension
        var dest = folder.appendingPathComponent(src.lastPathComponent)
        var n = 2
        while fm.fileExists(atPath: dest.path) {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            dest = folder.appendingPathComponent(name)
            n += 1
        }
        return dest
    }
}
