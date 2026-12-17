import Foundation

@MainActor
final class CalibreRelease: ObservableObject {
    static let shared = CalibreRelease()
    private nonisolated static let key = "calibreVersion"

    nonisolated static var configured: String { UserDefaults.standard.string(forKey: key) ?? "" }
    @Published private(set) var status: String?
    @Published private(set) var active: String?
    @Published private(set) var error: String?
    @Published private(set) var details: String?
    @Published private(set) var versions: [String] = []
    private var fetchingVersions = false

    nonisolated static func isValid(_ version: String) -> Bool {
        version.range(of: #"^\d{1,2}\.\d{1,3}\.\d{1,3}$"#, options: .regularExpression) != nil
    }

    private struct ReleaseError: LocalizedError { let errorDescription: String? }

    /// Called from the VM's monitoring thread.
    nonisolated static func report(status: String?, active: String?, error: String?) {
        Task { @MainActor in shared.update(status: status, active: active, error: error) }
    }

    private func update(status: String?, active: String?, error: String?) {
        self.status = (status?.isEmpty ?? true) ? nil : status
        self.error = error
        if let active = active, active != self.active {
            self.active = active
            lookup(active)
        }
    }

    func loadVersions() {
        guard versions.isEmpty, !fetchingVersions else { return }
        fetchingVersions = true
        DispatchQueue.global(qos: .utility).async {
            var found: [String] = []
            for page in 1...3 {
                guard let data = try? Self.curl("https://api.github.com/repos/kovidgoyal/calibre/releases?per_page=100&page=\(page)"),
                      let releases = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { break }
                for release in releases {
                    guard let tag = release["tag_name"] as? String, tag.hasPrefix("v"),
                          release["draft"] as? Bool != true, release["prerelease"] as? Bool != true else { continue }
                    let version = String(tag.dropFirst())
                    let parts = version.split(separator: ".").compactMap { Int($0) }
                    if Self.isValid(version), parts.count == 3, parts[0] >= 7 { found.append(version) }
                }
                if found.count >= 60 { break }
            }
            let versions = found
            Task { @MainActor in
                self.fetchingVersions = false
                self.versions = versions
            }
        }
    }

    private nonisolated static func curl(_ url: String) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = ["-fsSL", "--max-time", "30", url]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ReleaseError(errorDescription: "couldn't fetch \(url)") }
        return data
    }

    func save(_ typed: String) {
        let version = typed.trimmingCharacters(in: .whitespaces)
        guard version.isEmpty || Self.isValid(version) else {
            error = "Use a version like 9.19.0, or leave it empty for the latest"
            return
        }
        error = nil
        let changed = version != Self.configured
        UserDefaults.standard.set(version, forKey: Self.key)
        if version.isEmpty { lookup(active) } else { lookup(version) }
        if changed { CalibreVM.warmUp() }
    }

    private func lookup(_ version: String?) {
        details = nil
        guard let version = version else { return }
        DispatchQueue.global(qos: .utility).async {
            let found = try? Self.bundled(version)
            Task { @MainActor in
                if let found = found { self.details = "calibre \(version): " + found }
            }
        }
    }

    private nonisolated static func bundled(_ version: String) throws -> String {
        let data = try curl("https://raw.githubusercontent.com/kovidgoyal/calibre/v\(version)/bypy/sources.json")
        guard let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ReleaseError(errorDescription: "no sources.json")
        }
        func versionOf(_ key: String) -> String? {
            for item in items {
                guard let name = item["name"] as? String, name == key || name.hasPrefix(key + " ") else { continue }
                if let space = name.firstIndex(of: " ") { return String(name[name.index(after: space)...]) }
                let file = ((item["unix"] as? [String: Any])?["filename"] as? String) ?? ""
                if let r = file.range(of: #"\d+(\.\d+)+"#, options: .regularExpression) { return String(file[r]) }
                return item["version"] as? String
            }
            return nil
        }
        let python = versionOf("python"), qt = versionOf("qt-base"), openssl = versionOf("openssl")
        let line = [python.map { "Python \($0)" }, qt.map { "Qt \($0)" }, openssl.map { "OpenSSL \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? "(nothing listed)" : line
    }
}
