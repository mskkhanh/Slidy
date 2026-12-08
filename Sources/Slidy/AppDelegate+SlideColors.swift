import AppKit

/// Right-click on the empty slide: change the slide's background and text color. These are real edits of the slide in the file.
extension AppDelegate {
    static let backgroundPresets: [(String, String)] = [
        ("Cream", "FBF8F1"), ("White", "FFFFFF"), ("Honey", "F5B83D"), ("Ink", "1F2937"), ("Black", "000000"), ("Navy", "1E3A8A"), ("Forest", "14532D")
    ]
    func makeBackgroundMenu() -> NSMenu {
        let menu = NSMenu()
        let background = NSMenu()
        for (name, hex) in Self.backgroundPresets {
            let item = menuItem(name, #selector(pickBackground(_:))); item.representedObject = hex
            item.image = Self.swatch(NSColor(hex: hex)); background.addItem(item)
        }
        background.addItem(.separator()); background.addItem(menuItem("Custom…", #selector(customBackground)))
        let text = NSMenu()
        text.addItem(menuItem("Auto", #selector(autoText)))
        text.addItem(menuItem("Light", #selector(lightText)))
        text.addItem(menuItem("Dark", #selector(darkText)))
        text.addItem(.separator()); text.addItem(menuItem("Custom…", #selector(customText)))
        let backgroundItem = NSMenuItem(title: "Background", action: nil, keyEquivalent: ""); backgroundItem.submenu = background
        let textItem = NSMenuItem(title: "Text Color", action: nil, keyEquivalent: ""); textItem.submenu = text
        menu.addItem(backgroundItem); menu.addItem(textItem)
        return menu
    }
    static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            color.setFill(); path.fill()
            NSColor(white: 0.5, alpha: 0.6).setStroke(); path.lineWidth = 1; path.stroke()
            return true
        }
    }
    private var colorsReady: Bool { presentation != nil && !busy && showWindow == nil && window.attachedSheet == nil && !canvas.presenting }
    @objc func pickBackground(_ item: NSMenuItem) {
        guard let hex = item.representedObject as? String else { return }
        editSlideColors { presentation, slide in
            presentation.setBackground(NSColor(hex: hex), of: slide); presentation.recolorText(of: slide, .auto)
        }
    }
    @objc func autoText() { editSlideColors { $0.recolorText(of: $1, .auto) } }
    @objc func lightText() { editSlideColors { $0.recolorText(of: $1, .light) } }
    @objc func darkText() { editSlideColors { $0.recolorText(of: $1, .dark) } }
    @objc func customBackground() {
        guard colorsReady, let slide = presentation?.slides[index] else { return }
        SlideColorSession.begin(delegate: self, slide: slide, color: slide.background) { presentation, slide, color in
            presentation.setBackground(color, of: slide); presentation.recolorText(of: slide, .auto)
        }
    }
    @objc func customText() {
        guard colorsReady, let slide = presentation?.slides[index] else { return }
        let current = slide.items.first { !$0.text.isEmpty }?.paragraphs.first?.text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        SlideColorSession.begin(delegate: self, slide: slide, color: current ?? SlideInk.ink) { presentation, slide, color in
            presentation.recolorText(of: slide, .custom(color))
        }
    }
    /// One undo step: applies `change` to the current slide, then redraws it.
    func editSlideColors(_ change: (Presentation, Slide) -> Void) {
        guard colorsReady, let presentation else { return }
        canvas.finishEditing(commit: true)
        checkpoint()
        let slide = presentation.slides[index]
        change(presentation, slide)
        refreshAfterColorEdit(slide)
    }
    func refreshAfterColorEdit(_ slide: Slide) {
        guard let presentation else { return }
        do { try presentation.reparse(slide) } catch { showError(error); return }
        canvas.display(slide, in: presentation); didChange()
    }
}

/// A custom color chosen live in the system color panel: every change starts again from the slide as it was, so it is one undo step.
final class SlideColorSession: NSObject {
    private static var current: SlideColorSession?
    private weak var delegate: AppDelegate?
    private let slide: Slide
    private let snapshot: String
    private let apply: (Presentation, Slide, NSColor) -> Void
    private var registered = false
    private var closeObserver: NSObjectProtocol?
    private init(delegate: AppDelegate, slide: Slide, apply: @escaping (Presentation, Slide, NSColor) -> Void) {
        self.delegate = delegate; self.slide = slide; self.apply = apply; snapshot = slide.document.xmlString
    }
    static func begin(delegate: AppDelegate, slide: Slide, color: NSColor, apply: @escaping (Presentation, Slide, NSColor) -> Void) {
        current?.end()
        delegate.canvas.finishEditing(commit: true)
        let session = SlideColorSession(delegate: delegate, slide: slide, apply: apply)
        current = session
        let panel = NSColorPanel.shared
        panel.showsAlpha = false; panel.isContinuous = true
        panel.color = color
        panel.setTarget(session); panel.setAction(#selector(changed(_:)))
        session.closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { _ in session.end() }
        panel.makeKeyAndOrderFront(nil)
    }
    @objc func changed(_ panel: NSColorPanel) {
        guard let delegate, let presentation = delegate.presentation, presentation.slides.indices.contains(delegate.index), presentation.slides[delegate.index] === slide else { end(); return }
        if !registered { registered = true; delegate.checkpoint() }
        do { slide.document = try xml(snapshot) } catch { delegate.showError(error); end(); return }
        apply(presentation, slide, panel.color)
        delegate.refreshAfterColorEdit(slide)
    }
    private func end() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        let panel = NSColorPanel.shared
        if Self.current === self { panel.setTarget(nil); panel.setAction(nil); Self.current = nil }
    }
}
