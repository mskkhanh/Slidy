import AppKit

// Button tooltips without the system's hover delay: a small black label (with the shortcut in gray) that appears the
// moment the pointer enters, and goes on exit, click, key press, scroll or when the window stops being key.

extension NSView {
    /// Sets (or updates) this view's instant tooltip. Use it instead of `toolTip` on buttons and small icons.
    func setTip(_ text: String, _ shortcut: String = "") {
        toolTip = nil
        setAccessibilityHelp(shortcut.isEmpty ? text : "\(text) (\(shortcut))")
        if let tip = objc_getAssociatedObject(self, &InstantTip.key) as? InstantTip {
            tip.text = text; tip.shortcut = shortcut
            InstantTip.refresh(tip)
            return
        }
        let tip = InstantTip(view: self, text: text, shortcut: shortcut)
        objc_setAssociatedObject(self, &InstantTip.key, tip, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: tip, userInfo: nil))
    }
}

/// One per view with a tooltip: owns its hover tracking. All of them share one panel.
final class InstantTip: NSResponder {
    fileprivate static var key: UInt8 = 0
    private weak var view: NSView?
    fileprivate var text: String
    fileprivate var shortcut: String
    /// The row behind a button may have its own (delayed) system tooltip: it is set aside while the pointer is on the button.
    private weak var muted: NSView?
    private var mutedText: String?

    private static var panel: NSPanel?
    private static weak var current: InstantTip?
    private static var monitor: Any?
    private static var observers: [NSObjectProtocol] = []

    fileprivate init(view: NSView, text: String, shortcut: String) {
        self.view = view; self.text = text; self.shortcut = shortcut
        super.init()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) {
        if let cell = view?.superview as? NSTableCellView, let own = cell.toolTip { muted = cell; mutedText = own; cell.toolTip = nil }
        InstantTip.show(self)
    }
    override func mouseExited(with event: NSEvent) {
        if let mutedText { muted?.toolTip = mutedText; self.mutedText = nil }
        if InstantTip.current === self { InstantTip.hide() }
    }

    fileprivate static func refresh(_ tip: InstantTip) { if current === tip { show(tip) } }

    private static func show(_ tip: InstantTip) {
        hide()
        guard let view = tip.view, let window = view.window, !view.isHiddenOrHasHiddenAncestor else { return }
        let content = bubble(tip.text, tip.shortcut)
        let panel = NSPanel(contentRect: content.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.ignoresMouseEvents = true; panel.animationBehavior = .none; panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = content
        panel.setFrameOrigin(origin(for: content.frame.size, below: window.convertToScreen(view.convert(view.bounds, to: nil)), on: window.screen))
        window.addChildWindow(panel, ordered: .above)
        self.panel = panel; current = tip
        // The button can move away or vanish without a mouseExited (a click, a shortcut, a scroll): drop the label then.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { event in hide(); return event }
        observers = [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: nil) { _ in hide() }
        }
    }

    static func hide() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers = []
        if let panel { panel.parent?.removeChildWindow(panel); panel.orderOut(nil) }
        panel = nil; current = nil
    }

    /// Centered under the button, kept on screen; above it when there is no room below.
    static func origin(for size: NSSize, below anchor: NSRect, on screen: NSScreen?) -> NSPoint {
        var point = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 5)
        if let area = screen?.visibleFrame {
            point.x = min(max(point.x, area.minX + 4), area.maxX - size.width - 4)
            if point.y < area.minY + 4 { point.y = anchor.maxY + 5 }
        }
        return NSPoint(x: point.x.rounded(), y: point.y.rounded())
    }

    static func bubble(_ text: String, _ shortcut: String) -> NSView {
        let line = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.92, alpha: 1)])
        if !shortcut.isEmpty {
            line.append(NSAttributedString(string: "  " + shortcut, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.55, alpha: 1)]))
        }
        let label = NSTextField(labelWithAttributedString: line)
        label.sizeToFit()
        let box = NSView(frame: NSRect(x: 0, y: 0, width: label.frame.width + 14, height: label.frame.height + 8))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.black.cgColor
        box.layer?.cornerRadius = 5
        box.layer?.borderWidth = 1; box.layer?.borderColor = NSColor(white: 0.25, alpha: 1).cgColor
        label.setFrameOrigin(NSPoint(x: 7, y: 4))
        box.addSubview(label)
        return box
    }
}
