import AppKit

enum MoveToApplications {
    private static let dontAskKey = "dontAskToMoveToApplications"

    /// Offers to copy the app into Applications and relaunch from there. Returns true when the app is about to be
    /// replaced by the copy (so the caller should not finish launching); `relaunchFailed` runs if the copy can't start.
    @MainActor
    static func offer(relaunchFailed: @escaping () -> Void) -> Bool {
        let app = Bundle.main.bundleURL
        let applications = ["/Applications", NSHomeDirectory() + "/Applications"]
        guard !applications.contains(where: { app.path.hasPrefix($0 + "/") }),
              !UserDefaults.standard.bool(forKey: dontAskKey) else { return false }

        let alert = NSAlert()
        alert.messageText = "Move Abrakabook to the Applications folder?"
        alert.informativeText = "It's running from \(app.deletingLastPathComponent().path). In Applications it shows up in Launchpad and Spotlight, and you can quit and reopen it from there."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not Now")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        NSApp.bringToFront()
        let answer = alert.runModal()
        guard answer == .alertFirstButtonReturn else {
            if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: dontAskKey) }
            return false
        }

        let destination = URL(fileURLWithPath: "/Applications/" + app.lastPathComponent)
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: destination.path) { try fm.trashItem(at: destination, resultingItemURL: nil) }
            try fm.copyItem(at: app, to: destination)
        } catch {
            fail("Abrakabook couldn't be moved", error)
            return false
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: destination, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error = error {
                    fail("The copy in Applications couldn't be opened", error)
                    relaunchFailed()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
        return true
    }

    @MainActor
    private static func fail(_ title: String, _ error: Error) {
        let failed = NSAlert()
        failed.messageText = title
        failed.informativeText = error.localizedDescription + "\n\nIt keeps running from where it is. You can drag it into the Applications folder yourself."
        failed.runModal()
    }
}
