import AppKit
import UniformTypeIdentifiers

// Presentation: inside the editor window by default, full screen as a separate command.
extension AppDelegate {
    /// Full screen presentation (⇧⌘P).
    @objc func presentFullScreen() {
        guard let presentation, !busy else { return }; canvas.finishEditing(commit: true)
        if showWindow != nil { return }
        let screen = window.screen ?? NSScreen.main!
        let player = PresentationWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        player.isReleasedWhenClosed = false; player.backgroundColor = .black
        let playerCanvas = CanvasView(frame: NSRect(origin: .zero, size: screen.frame.size)); player.contentView = playerCanvas
        showIndex = index; playerCanvas.display(presentation.slides[index], in: presentation, presenting: true)
        let number = SlideNumberLabel(); number.translatesAutoresizingMaskIntoConstraints = false
        playerCanvas.addSubview(number)
        NSLayoutConstraint.activate([number.leadingAnchor.constraint(equalTo: playerCanvas.leadingAnchor, constant: 16), number.bottomAnchor.constraint(equalTo: playerCanvas.bottomAnchor, constant: -12)])
        showNumber = number; updateShowNumber(); refreshPresentingDot(old: nil)
        playerCanvas.onNavigate = { [weak self] direction in self?.navigateShow(direction) }
        playerCanvas.onJumpSlide = { [weak self] direction in self?.navigateShow(direction, complete: true) }
        playerCanvas.onExit = { [weak self] in self?.endShow() }
        player.level = .mainMenu + 1; player.collectionBehavior = [.fullScreenAuxiliary]
        showWindow = player; showCanvas = playerCanvas
        player.makeKeyAndOrderFront(nil); player.makeFirstResponder(playerCanvas)
    }
    /// ⌘F: presents inside the editor window (no full screen); the slide is scaled to fit the window. A black layer covers every sidebar and top bar control;
    /// nothing underneath is changed, so leaving puts it all back exactly as it was. Display only.
    @objc func presentSlides() {
        if inWindowShow != nil { endShow(); return }
        guard let presentation, !busy, showWindow == nil, window.attachedSheet == nil, let root = window.contentView else { return }
        canvas.finishEditing(commit: true)
        let cover = NSView(); cover.wantsLayer = true; cover.layer?.backgroundColor = NSColor.black.cgColor
        cover.translatesAutoresizingMaskIntoConstraints = false
        let playerCanvas = CanvasView(frame: root.bounds); playerCanvas.translatesAutoresizingMaskIntoConstraints = false
        cover.addSubview(playerCanvas)
        root.addSubview(cover, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            cover.leadingAnchor.constraint(equalTo: root.leadingAnchor), cover.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            cover.topAnchor.constraint(equalTo: root.topAnchor), cover.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            playerCanvas.leadingAnchor.constraint(equalTo: cover.leadingAnchor), playerCanvas.trailingAnchor.constraint(equalTo: cover.trailingAnchor),
            playerCanvas.topAnchor.constraint(equalTo: cover.topAnchor), playerCanvas.bottomAnchor.constraint(equalTo: cover.bottomAnchor)
        ])
        showIndex = index
        playerCanvas.display(presentation.slides[index], in: presentation, presenting: true)
        playerCanvas.onNavigate = { [weak self] direction in self?.navigateShow(direction) }
        playerCanvas.onJumpSlide = { [weak self] direction in self?.navigateShow(direction, complete: true) }
        playerCanvas.onExit = { [weak self] in self?.endShow() }
        showWindow = window; showCanvas = playerCanvas; inWindowShow = cover
        (window as? SlideEditorWindow)?.inWindowShow = true
        window.makeFirstResponder(playerCanvas)
    }
    func navigateShow(_ direction: Int, complete: Bool = false) {
        guard let presentation else { return }
        var next = showIndex + direction
        while presentation.slides.indices.contains(next), presentation.slides[next].isHidden { next += direction }   // hidden slides are skipped
        guard presentation.slides.indices.contains(next) else { return }
        let previous = showIndex
        showIndex = next; refreshPresentingDot(old: previous)
        showCanvas?.display(presentation.slides[showIndex], in: presentation, presenting: true)
        // Coming back to an earlier slide, or jumping with ⌘↑/⌘↓, shows it complete with every effect already revealed.
        if direction < 0 || complete { showCanvas?.revealAll() }
        updateShowNumber()
    }
    func updateShowNumber() {
        guard let presentation else { return }
        showNumber?.stringValue = "\(showIndex + 1)/\(presentation.slides.count)"
    }
    func endShow() {
        let last = showIndex
        if let cover = inWindowShow {
            cover.removeFromSuperview(); inWindowShow = nil; showWindow = nil; showCanvas = nil
            (window as? SlideEditorWindow)?.inWindowShow = false
            window.makeFirstResponder(canvas)
        } else { showWindow?.close(); showWindow = nil; showCanvas = nil; showNumber = nil; window.makeKeyAndOrderFront(nil) }
        refreshPresentingDot(old: last)
        // The editor continues on the slide the presentation ended on (not the one it started from).
        if let presentation, presentation.slides.indices.contains(last), last != index {
            index = last
            if recentsMode { canvas.display(presentation.slides[last], in: presentation); updateStatus() }
            else { table.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false); table.scrollRowToVisible(last) }   // shows the slide too
        }
    }
    /// The small dot beside the slide that is on screen while presenting.
    func refreshPresentingDot(old: Int?) {
        guard presentation != nil, !recentsMode else { return }
        var rows = IndexSet(integer: showIndex)
        if let old { rows.insert(old) }
        rows = rows.filteredIndexSet { $0 < table.numberOfRows }
        table.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: 0))
    }
}
