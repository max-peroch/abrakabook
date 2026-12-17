import AppKit
import SwiftUI

/// The Settings window (⌘,): an ordinary window instead of a view swapped into the popover.
@MainActor
final class SettingsWindowController: NSWindowController {
    init(plugins: PluginStore) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 440),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Abrakabook Settings"
        window.contentViewController = NSHostingController(rootView: ConfigView(plugins: plugins))
        window.contentMinSize = NSSize(width: 420, height: 380)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("AbrakabookSettings")
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        present()
        // Called from a menu item or a closing popover, macOS ignores an activation made while they are still
        // dismissing, which leaves the window open but buried behind the other app. Do it again once they are gone.
        DispatchQueue.main.async { [weak self] in self?.present() }
    }

    private func present() {
        window?.orderFrontRegardless()
        NSApp.bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }
}
