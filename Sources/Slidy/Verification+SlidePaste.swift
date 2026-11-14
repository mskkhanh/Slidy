#if DEBUG
import AppKit

extension Verification {
    /// `--slidepaste source.pptx destination.pptx sourceRow destinationRow [rows...]` (copies of decks only): ⌘C on slides of the
    /// source in the slide list, open the destination, ⌘V after a slide there; then undo, redo and the saved file are checked.
    static func slidePaste(arguments: [String]) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        SlideClipboard.board = NSPasteboard(name: NSPasteboard.Name("slidy-test-\(UUID().uuidString)"))
        let delegate = AppDelegate(); app.delegate = delegate
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        func open(_ path: String) -> Presentation? {
            delegate.openURL(URL(fileURLWithPath: path))
            let deadline = Date().addingTimeInterval(15)
            while (delegate.presentation == nil || delegate.presentation?.source.path != URL(fileURLWithPath: path).path || delegate.busy), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            return delegate.presentation
        }
        func command(_ key: String) {
            delegate.window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
            let n = delegate.window.windowNumber
            if key == "c" { _ = delegate.window.firstResponder?.tryToPerform(Selector(("copy:")), with: nil); RunLoop.current.run(until: Date().addingTimeInterval(0.4)); return }   // the menu's Copy goes down the responder chain of the key window, which a test has none of
            _ = NSApp.mainMenu?.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: n, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "c" ? 8 : 9)!)
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        guard let source = open(arguments[0]) else { print("source did not open"); return }
        let sourceBytes = (try? Data(contentsOf: URL(fileURLWithPath: arguments[0]))) ?? Data()
        let sourceRows = ([Int(arguments[2])!] + arguments.dropFirst(4).compactMap { Int($0) }).map { $0 - 1 }
        delegate.table.selectRowIndexes(IndexSet(sourceRows), byExtendingSelection: false)
        delegate.window.makeFirstResponder(delegate.table)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let sourceXML = source.slides.map { $0.document.xmlString }
        print("  list focused \(delegate.window.firstResponder === delegate.table), key window \(delegate.window.isKeyWindow)")
        command("c")
        guard let payload = SlideClipboard.read() else { print("  ⌘C put no slide on the clipboard"); return }
        print("  ⌘C: \(payload.slides.count) slide(s), \(payload.parts.count) parts, layout \"\(payload.slides[0].layoutName ?? "-")\", fonts \(payload.slides[0].majorFont)/\(payload.slides[0].minorFont)")
        print("  clipboard text: \(SlideClipboard.board.string(forType: .string) ?? "")".prefix(120))
        guard let destination = open(arguments[1]) else { print("destination did not open"); return }
        let before = destination.slides.count
        let row = Int(arguments[3])! - 1
        delegate.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        delegate.window.makeFirstResponder(delegate.table)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let beforeTitles = destination.slides.map(\.title)
        command("v")
        let n = payload.slides.count
        print("  ⌘V after slide \(row + 1): \(before) -> \(destination.slides.count) slides, selected \(delegate.selectedSlideRows.map { $0 + 1 })")
        let titles = destination.slides.map(\.title)
        print("  pasted titles: \(titles[(row + 1)..<min(titles.count, row + 1 + n)].map { String($0.prefix(30)) }) ; neighbours unchanged \(Array(titles[..<(row + 1)]) == Array(beforeTitles[..<(row + 1)]) && Array(titles[(row + 1 + n)...]) == Array(beforeTitles[(row + 1)...]))")
        for k in 0..<n { let pasted = destination.slides[row + 1 + k]; print("  slide \(row + 2 + k): \(pasted.path), layout \(destination.related(pasted.path, type: "slideLayouts") ?? "-"), \(pasted.items.count) objects, fade steps \(pasted.fadeSequence.count), warnings \(pasted.warnings)") }
        // A picture of every pasted slide.
        let out = (arguments[1] as NSString).deletingLastPathComponent
        for k in 0..<n {
            let canvas = CanvasView(frame: CGRect(x: 0, y: 0, width: 960, height: 540)); canvas.usesNightMode = false
            canvas.display(destination.slides[row + 1 + k], in: destination); canvas.layoutSubtreeIfNeeded()
            if let bitmap = slidePicture(canvas), let png = bitmap.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: out + "/pasted-\(k + 1).png")) }
        }
        // Undo and redo.
        delegate.undo.undo(); RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        print("  undo: \(destination.slides.count) slides, titles back \(destination.slides.map(\.title) == beforeTitles)")
        delegate.undo.redo(); RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        print("  redo: \(destination.slides.count) slides")
        // Save and reopen.
        delegate.flushSave()
        let saved = try? Presentation(url: URL(fileURLWithPath: arguments[1]))
        print("  saved and reopened: \(saved?.slides.count ?? -1) slides, titles \(saved.map { $0.slides.map(\.title) == destination.slides.map(\.title) } ?? false)")
        // The source is untouched.
        print("  source file unchanged: \((try? Data(contentsOf: URL(fileURLWithPath: arguments[0]))) == sourceBytes), source slides xml unchanged in memory: \(source.slides.map { $0.document.xmlString } == sourceXML)")
        // Paste again right away: the names of copied parts must not clash.
        delegate.window.makeFirstResponder(delegate.table); command("v")
        delegate.flushSave()
        print("  pasted a second time: \(destination.slides.count) slides")
    }
}
#endif
