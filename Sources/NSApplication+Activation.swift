import AppKit

extension NSApplication {
    /// Brings this app to the front. It is a menu bar app, so it is never active by itself.
    func bringToFront() {
        #if compiler(>=5.9)
        if #available(macOS 14, *) {
            activate()
            return
        }
        #endif
        activate(ignoringOtherApps: true)
    }
}
