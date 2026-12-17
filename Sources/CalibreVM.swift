import Foundation

enum CalibreVM {
    static let folder = PluginFolders.support.appendingPathComponent("vm", isDirectory: true)
    static var kernel: URL { folder.appendingPathComponent("vmlinuz") }
    static var initrd: URL { folder.appendingPathComponent("initrd.img") }
    static var rootDisk: URL { folder.appendingPathComponent("root.img") }
    static var guestScripts: URL? { Bundle.main.resourceURL?.appendingPathComponent("vm", isDirectory: true) }

    static let memoryChoices = [512, 1024, 2048, 3072, 4096]
    static let defaultMemoryMB = 1024
    private static let memoryKey = "vmMemoryMB"
    static var memoryMB: Int {
        let saved = UserDefaults.standard.integer(forKey: memoryKey)
        return saved > 0 ? saved : defaultMemoryMB
    }

    static func setMemory(_ mb: Int) {
        UserDefaults.standard.set(mb, forKey: memoryKey)
        warmUp()
    }

    static let imageVersion = 2
    static var imageMarker: URL { folder.appendingPathComponent("image-version") }

    static var isInstalled: Bool {
        let fm = FileManager.default
        guard [kernel, initrd, rootDisk].allSatisfy({ fm.fileExists(atPath: $0.path) }),
              let marker = try? String(contentsOf: imageMarker) else { return false }
        return Int(marker.trimmingCharacters(in: .whitespacesAndNewlines)) == imageVersion
    }

    static func run(_ plugin: Plugin, input: URL, outputDir: URL) throws {
        guard let scripts = guestScripts, FileManager.default.fileExists(atPath: scripts.path) else {
            throw PluginError.failed(plugin: plugin.name, status: -1, output: "The app's guest scripts are missing: rebuild it with build.sh")
        }
        try Guest.shared.run(plugin, input: input, outputDir: outputDir, scripts: scripts)
    }

    static func warmUp() {
        guard isInstalled, let scripts = guestScripts else { return }
        DispatchQueue.global(qos: .utility).async { Guest.shared.warmUp(scripts: scripts) }
    }

    static func removeLeftovers() {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        let uuid = #"^Abrakabook-[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$"#
        for name in (try? fm.contentsOfDirectory(atPath: tmp.path)) ?? []
        where name.hasPrefix("Abrakabook-vm-") || name.range(of: uuid, options: .regularExpression) != nil {
            try? fm.removeItem(at: tmp.appendingPathComponent(name))
        }
    }

    static func shutDown() { Guest.shared.stop(); Guest.shared.waitUntilStopped() }

    private final class Guest {
        static let shared = Guest()

        private let oneJob = NSLock()
        private let state = NSLock()
        private var handle: VMHandle?
        private var running = false
        private var jobs: URL?
        private var pluginsFolder: URL?
        private var bootedMemoryMB = 0
        private var bootedVersion = ""
        private var console = ""

        private var isRunning: Bool { state.lock(); defer { state.unlock() }; return running }
        private var consoleTail: String {
            state.lock(); defer { state.unlock() }
            return String(console.split(separator: "\n").suffix(15).joined(separator: "\n"))
        }

        func stop() {
            state.lock(); let h = handle; state.unlock()
            h?.stop()
        }

        func waitUntilStopped() {
            for _ in 0..<100 where isRunning { Thread.sleep(forTimeInterval: 0.05) }
        }

        private func start(scripts: URL, plugins: URL) throws -> URL {
            state.lock()
            let memory = CalibreVM.memoryMB
            let version = CalibreRelease.configured
            if running, let jobs = jobs, pluginsFolder == plugins, bootedMemoryMB == memory, bootedVersion == version { state.unlock(); return jobs }
            let old = handle
            state.unlock()
            old?.stop()

            let fm = FileManager.default
            let jobs = fm.temporaryDirectory.appendingPathComponent("Abrakabook-vm-jobs-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: jobs, withIntermediateDirectories: true)
            let h = VMHandle()
            let wanted = version
            guard wanted.isEmpty || CalibreRelease.isValid(wanted) else {
                throw PluginError.failed(plugin: "calibre", status: -1,
                                         output: "\"\(wanted)\" isn't a calibre version (like 9.19.0). Fix it on the calibre & VM tab of the settings.")
            }
            try (wanted.isEmpty ? "latest" : wanted).write(to: jobs.appendingPathComponent("version-wanted"),
                                                          atomically: true, encoding: .utf8)
            let scratch = fm.temporaryDirectory.appendingPathComponent("Abrakabook-vm-scratch-\(UUID().uuidString).img")
            guard fm.createFile(atPath: scratch.path, contents: nil),
                  let file = try? FileHandle(forWritingTo: scratch) else {
                throw PluginError.failed(plugin: "calibre", status: -1, output: "couldn't make the VM's scratch disk")
            }
            try file.truncate(atOffset: 4 * 1024 * 1024 * 1024)
            try file.close()
            let spec = VMSpec(
                kernel: kernel, initrd: initrd,
                commandLine: "console=hvc0 root=/dev/vda ro rootfstype=ext4 rootflags=noload init=/sbin/vm-init loglevel=3 quiet",
                disks: [(rootDisk, true), (scratch, false)],
                shares: [VMShare(tag: "vm", url: scripts, readOnly: true),
                         VMShare(tag: "jobs", url: jobs),
                         VMShare(tag: "config", url: PluginFolders.calibreConfig),
                         VMShare(tag: "plugins", url: plugins, readOnly: true)],
                cpus: 4, memoryMB: memory, network: true, timeout: 10 * 365 * 24 * 3600)
            state.lock()
            handle = h; running = true; self.jobs = jobs; pluginsFolder = plugins; bootedMemoryMB = memory; bootedVersion = version; console = ""
            state.unlock()
            Thread.detachNewThread { [self] in
                let result = VirtualMachineRunner.run(spec, console: { [self] text in
                    state.lock(); console = String((console + text).suffix(64 * 1024)); state.unlock()
                }, handle: h)
                state.lock()
                if case .failed(let message) = result.outcome { console += "\n" + message }
                if handle === h { running = false }
                state.unlock()
                try? fm.removeItem(at: jobs)
                try? fm.removeItem(at: scratch)
            }
            Thread.detachNewThread { [self] in
                while isRunning && handleIs(h) {
                    let status = try? String(contentsOf: jobs.appendingPathComponent("status"))
                    let version = try? String(contentsOf: jobs.appendingPathComponent("version"))
                    let failure = try? String(contentsOf: jobs.appendingPathComponent("failed"))
                    CalibreRelease.report(status: status?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   active: version?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   error: failure.map { "calibre couldn't be installed in the VM: " + $0 })
                    if fm.fileExists(atPath: jobs.appendingPathComponent("ready").path) || failure != nil { break }
                    Thread.sleep(forTimeInterval: 0.4)
                }
            }
            return jobs
        }

        private func handleIs(_ h: VMHandle) -> Bool { state.lock(); defer { state.unlock() }; return handle === h }

        private func waitUntilReady(_ jobs: URL, failure: (Int32, String) -> PluginError) throws {
            let fm = FileManager.default
            let deadline = Date().addingTimeInterval(1800)
            while !fm.fileExists(atPath: jobs.appendingPathComponent("ready").path) {
                if let text = try? String(contentsOf: jobs.appendingPathComponent("failed")) {
                    throw failure(-1, "calibre couldn't be installed in the VM: " + text)
                }
                if !isRunning {
                    throw failure(-1, "the virtual machine stopped\n" + consoleTail)
                }
                if Date() > deadline {
                    stop()
                    throw failure(-1, "installing calibre took too long")
                }
                Thread.sleep(forTimeInterval: 0.2)
            }
        }

        func warmUp(scripts: URL) {
            oneJob.lock(); defer { oneJob.unlock() }
            _ = try? start(scripts: scripts, plugins: PluginFolders.support.appendingPathComponent("Plugins", isDirectory: true))
        }

        func run(_ plugin: Plugin, input: URL, outputDir: URL, scripts: URL) throws {
            let spec = ["zip": plugin.url.lastPathComponent, "name": input.lastPathComponent]
            try execute(label: plugin.name, archive: false, spec: spec, input: input,
                        plugins: plugin.url.deletingLastPathComponent(), scripts: scripts, timeout: PluginRunner.timeout) { out in
                let fm = FileManager.default
                for file in try fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil) {
                    try fm.moveItem(at: file, to: outputDir.appendingPathComponent(file.lastPathComponent))
                }
            }
        }

        func execute<T>(label: String, archive: Bool, spec: [String: Any], input: URL?, plugins: URL, scripts: URL,
                        timeout: TimeInterval, collect: (URL) throws -> T) throws -> T {
            oneJob.lock()
            defer { oneJob.unlock() }
            let fm = FileManager.default
            func failure(_ status: Int32, _ output: String) -> PluginError {
                archive ? .archive(output) : .failed(plugin: label, status: status, output: output)
            }
            let jobs = try start(scripts: scripts, plugins: plugins)
            try waitUntilReady(jobs, failure: failure)
            let job = jobs.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fm.createDirectory(at: job.appendingPathComponent("in"), withIntermediateDirectories: true)
            try fm.createDirectory(at: job.appendingPathComponent("out"), withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: job) }
            if let input = input {
                try fm.copyItem(at: input, to: job.appendingPathComponent("in").appendingPathComponent(input.lastPathComponent))
            }
            try JSONSerialization.data(withJSONObject: spec).write(to: job.appendingPathComponent("spec.json"))
            if archive { fm.createFile(atPath: job.appendingPathComponent("archive").path, contents: nil) }
            fm.createFile(atPath: job.appendingPathComponent("go").path, contents: nil)

            let done = job.appendingPathComponent("done")
            let deadline = Date().addingTimeInterval(timeout)
            while !fm.fileExists(atPath: done.path) {
                if !isRunning {
                    throw failure(-1, "the virtual machine stopped\n" + consoleTail)
                }
                if Date() > deadline {
                    stop()
                    waitUntilStopped()
                    throw failure(-1, "took longer than \(Int(timeout))s\n" + consoleTail)
                }
                Thread.sleep(forTimeInterval: 0.05)
            }

            guard fm.fileExists(atPath: job.appendingPathComponent("ok").path) else {
                var message = (try? String(contentsOf: job.appendingPathComponent("error.txt"))) ?? ""
                let log = (try? String(contentsOf: job.appendingPathComponent("log"))) ?? ""
                if message.isEmpty { message = "the job finished without a result\n" + String(log.suffix(2000)) }
                let notes = log.split(separator: "\n").filter { $0.hasPrefix("[vm]") }.joined(separator: "\n")
                if !notes.isEmpty { message += "\n" + String(notes.suffix(1500)) }
                throw failure(1, message)
            }
            return try collect(job.appendingPathComponent("out"))
        }
    }

    static func archive<T>(_ spec: [String: Any], input: URL?, plugins: URL, collect: (URL) throws -> T) throws -> T {
        guard let scripts = guestScripts, FileManager.default.fileExists(atPath: scripts.path) else {
            throw PluginError.archive("The app's guest scripts are missing: rebuild it with build.sh")
        }
        try PluginRunner.requireVM { .archive($0) }
        return try Guest.shared.execute(label: "archive", archive: true, spec: spec, input: input, plugins: plugins,
                                        scripts: scripts, timeout: 120, collect: collect)
    }
}

/// A thread-safe copy of the VM set-up state, so the blocking plugin pipeline (which runs off the main thread) can
/// say what the VM is doing without hopping to the main actor.
final class VMSetupProgress: @unchecked Sendable {
    static let shared = VMSetupProgress()
    private let lock = NSLock()
    private var current: (building: Bool, status: String?) = (false, nil)

    var value: (building: Bool, status: String?) { lock.lock(); defer { lock.unlock() }; return current }
    func set(building: Bool, status: String?) { lock.lock(); current = (building, status); lock.unlock() }
}

@MainActor
final class VMImage: ObservableObject {
    static let shared = VMImage()

    @Published private(set) var ready = CalibreVM.isInstalled
    @Published private(set) var building = false { didSet { VMSetupProgress.shared.set(building: building, status: status) } }
    @Published private(set) var status: String? { didSet { VMSetupProgress.shared.set(building: building, status: status) } }
    @Published private(set) var error: String?

    func build() {
        guard !building else { return }
        building = true
        error = nil
        status = "Starting…"
        DispatchQueue.global(qos: .userInitiated).async {
            let message: String?
            do { try self.buildImage(); message = nil } catch { message = error.localizedDescription }
            Task { @MainActor in
                self.building = false
                self.ready = CalibreVM.isInstalled
                CalibreVM.warmUp()
                self.status = nil
                self.error = message
            }
        }
    }

    private nonisolated func report(_ text: String) {
        Task { @MainActor in self.status = text }
    }

    private struct BuildError: LocalizedError { let errorDescription: String? }

    private nonisolated func buildImage() throws {
        let fm = FileManager.default
        guard let scripts = CalibreVM.guestScripts else {
            throw BuildError(errorDescription: "The app's guest scripts are missing: rebuild it with build.sh")
        }
        let work = CalibreVM.folder.appendingPathComponent("build", isDirectory: true)
        try? fm.removeItem(at: work)
        let out = work.appendingPathComponent("out", isDirectory: true)
        try fm.createDirectory(at: out, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scripts.appendingPathComponent("installer/prepare-installer.sh").path,
                             work.path, scripts.appendingPathComponent("installer/installer-init").path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()

        // Read as the installer writes, so each "== step" line reaches the bubble while it happens, not after.
        var output = ""
        func take(_ line: String) {
            output += line + "\n"
            if line.hasPrefix("== ") { report(String(line.dropFirst(3))) }
        }
        var partial = Data()
        let reader = pipe.fileHandleForReading
        while case let chunk = reader.availableData, !chunk.isEmpty {   // empty means the installer closed its output
            partial.append(chunk)
            while let newline = partial.firstIndex(of: UInt8(ascii: "\n")) {
                take(String(decoding: partial[partial.startIndex..<newline], as: UTF8.self))
                partial.removeSubrange(partial.startIndex...newline)
            }
        }
        if !partial.isEmpty { take(String(decoding: partial, as: UTF8.self)) }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw BuildError(errorDescription: "Preparing the installer failed: " + String(output.suffix(600)))
        }

        let disk = work.appendingPathComponent("root.img")
        fm.createFile(atPath: disk.path, contents: nil)
        let handle = try FileHandle(forWritingTo: disk)
        try handle.truncate(atOffset: 8 * 1024 * 1024 * 1024)
        try handle.close()

        report("Starting the installer VM…")
        let spec = VMSpec(
            kernel: work.appendingPathComponent("installer-kernel"),
            initrd: work.appendingPathComponent("installer-initrd"),
            commandLine: "console=hvc0 rdinit=/init.install quiet",
            disks: [(disk, false)],
            shares: [VMShare(tag: "vm", url: scripts, readOnly: true), VMShare(tag: "out", url: out)],
            cpus: 4, memoryMB: 4096, network: true, timeout: 3600)
        var pending = ""
        let (outcome, console) = VirtualMachineRunner.run(spec) { chunk in
            pending += chunk
            let lines = pending.components(separatedBy: CharacterSet(charactersIn: "\r\n"))
            if let line = lines.dropLast().reversed().first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                self.report(String(line.suffix(70)))
            }
            pending = lines.last ?? ""
        }
        switch outcome {
        case .timedOut: throw BuildError(errorDescription: "The installer took more than an hour.")
        case .failed(let message): throw BuildError(errorDescription: message)
        case .poweredOff: break
        }
        guard fm.fileExists(atPath: out.appendingPathComponent("INSTALL-OK").path) else {
            throw BuildError(errorDescription: "The installer didn't finish:\n"
                             + console.split(separator: "\n").suffix(8).joined(separator: "\n"))
        }

        report("Finishing…")
        for (from, to) in [(out.appendingPathComponent("vmlinuz"), CalibreVM.kernel),
                           (out.appendingPathComponent("initrd.img"), CalibreVM.initrd),
                           (disk, CalibreVM.rootDisk)] {
            try? fm.removeItem(at: to)
            try fm.moveItem(at: from, to: to)
        }
        try? "\(CalibreVM.imageVersion)\n".write(to: CalibreVM.imageMarker, atomically: true, encoding: .utf8)
        try? fm.removeItem(at: work)
    }
}
