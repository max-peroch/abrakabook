import AppKit

/// Sits on top of the status item's button so files can be dropped straight on the menu bar icon. While a drag
/// hovers over it the popover opens, so the drop can also land on the bubble.
final class StatusItemDropView: NSView {
    var onDragEntered: (() -> Void)?
    var onDrop: (([URL]) -> Bool)?
    var onClick: (() -> Void)?
    var onSecondaryClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !Self.urls(in: sender).isEmpty else { return [] }
        onDragEntered?()
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.urls(in: sender)
        return !urls.isEmpty && (onDrop?(urls) ?? false)
    }

    // The button underneath is covered, so clicks are forwarded to what it would have done.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onSecondaryClick?() } else { onClick?() }
    }

    override func rightMouseDown(with event: NSEvent) { onSecondaryClick?() }

    private static func urls(in info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}
