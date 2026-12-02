import AppKit
import PDFKit
import UniformTypeIdentifiers

// File > Export to PDF…: one slide per page. Display only: it renders the slides as they are and never touches the .pptx.
extension AppDelegate {
    @objc func exportPDF() {
        guard let presentation, !busy else { return }; canvas.finishEditing(commit: true)
        let panel = NSSavePanel(); panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (savedURL ?? presentation.source).deletingPathExtension().lastPathComponent + ".pdf"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            guard let data = self.pdfData(of: presentation), (try? data.write(to: url, options: .atomic)) != nil else {
                self.showError(AppError.message("Couldn’t export the PDF.")); return
            }
        }
    }

    /// Hidden slides are left out, as in a presentation (all of them if every slide is hidden).
    func pdfData(of presentation: Presentation) -> Data? {
        let shown = presentation.slides.filter { !$0.isHidden }
        let slides = shown.isEmpty ? presentation.slides : shown
        let document = PDFDocument()
        for slide in slides {
            let margin: CGFloat = 28   // the editor canvas keeps this margin around the slide; the page is cut to the slide itself
            let page = CanvasView(frame: NSRect(x: 0, y: 0, width: presentation.size.width + margin * 2, height: presentation.size.height + margin * 2))
            page.usesNightMode = false
            page.display(slide, in: presentation); page.layoutSubtreeIfNeeded()
            let slideArea = NSRect(origin: CGPoint(x: margin, y: margin), size: presentation.size)
            guard let pdf = PDFDocument(data: page.dataWithPDF(inside: slideArea)), let first = pdf.page(at: 0) else { return nil }
            document.insert(first, at: document.pageCount)
        }
        return document.pageCount == 0 ? nil : document.dataRepresentation()
    }
}

#if DEBUG
extension Verification {
    /// `--pdf deck.pptx out.pdf`: exports the deck the way File > Export to PDF… does, without a window.
    static func pdf(arguments: [String]) {
        let app = NSApplication.shared
        let delegate = AppDelegate(); app.delegate = delegate
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        delegate.openURL(URL(fileURLWithPath: arguments[0]))
        let deadline = Date().addingTimeInterval(10)
        while delegate.presentation == nil, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        guard let presentation = delegate.presentation, let data = delegate.pdfData(of: presentation) else { print("export failed"); return }
        try? data.write(to: URL(fileURLWithPath: arguments[1])); print("pages: \(PDFDocument(data: data)?.pageCount ?? 0) of \(presentation.slides.count) slides")
    }
}
#endif
