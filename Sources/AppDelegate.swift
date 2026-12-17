import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let plugins = PluginStore()
    private lazy var store = DropStore(plugins: plugins)
    private lazy var settings = SettingsWindowController(plugins: plugins)
    private var started = false
    private var pendingURLs: [URL] = []

    func applicationWillTerminate(_ notification: Notification) {
        CalibreVM.shutDown()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if MoveToApplications.offer(relaunchFailed: { [weak self] in self?.start() }) { return }
        start()
    }

    private func start() {
        guard !started else { return }
        started = true
        NSApp.mainMenu = MainMenu.make(settings: #selector(showSettings), target: self)
        CalibreVM.removeLeftovers()
        if CalibreVM.isInstalled { CalibreVM.warmUp() } else { VMImage.shared.build() }
        setUpStatusItem()
        setUpPopover()
        if !pendingURLs.isEmpty { receive(pendingURLs) }
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }
        let icon = NSImage(named: "MenuBarIcon")
        icon?.isTemplate = true
        button.image = icon ?? NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil)
        button.setAccessibilityLabel("Abrakabook")
        button.toolTip = "Abrakabook: drop files here"

        let overlay = StatusItemDropView(frame: button.bounds)
        overlay.onClick = { [weak self] in self?.togglePopover() }
        overlay.onSecondaryClick = { [weak self] in self?.showStatusMenu() }
        overlay.onDragEntered = { [weak self] in self?.showPopover(activating: false) }
        overlay.onDrop = { [weak self] urls in self?.receive(urls); return true }
        button.addSubview(overlay)
    }

    private func setUpPopover() {
        // Transient: it closes on a click elsewhere and on Esc, like a menu. Dragging a file onto the icon opens it.
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: DropView(store: store, plugins: plugins,
                               onClose: { [weak self] in self?.closePopover() },
                               onSettings: { [weak self] in self?.showSettings() })
        )
    }

    // MARK: Opening files

    /// Files dropped on the app's icon in Finder or the Dock, or sent with Open With.
    func application(_ application: NSApplication, open urls: [URL]) {
        receive(urls)
    }

    /// Opening the app again (Spotlight, Finder) while it runs: it has no Dock icon or window, so show the bubble.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if started, !flag { showPopover() }
        return false
    }

    private func receive(_ urls: [URL]) {
        guard started else { pendingURLs += urls; return }
        pendingURLs = []
        showPopover(activating: false)
        store.handle(urls)
    }

    // MARK: Popover, menu, settings

    private func togglePopover() {
        popover.isShown ? closePopover() : showPopover()
    }

    private func showPopover(activating: Bool = true) {
        guard !popover.isShown, let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if activating {
            NSApp.bringToFront()
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func closePopover() {
        popover.performClose(nil)
    }

    private func showStatusMenu() {
        closePopover()
        statusItem.menu = MainMenu.statusMenu(settings: #selector(showSettings), target: self)
        statusItem.button?.performClick(nil)
        statusItem.menu = nil   // a permanent menu would swallow the plain click that opens the popover
    }

    @objc private func showSettings() {
        closePopover()
        plugins.message = nil
        plugins.reload()
        settings.show()
    }
}
