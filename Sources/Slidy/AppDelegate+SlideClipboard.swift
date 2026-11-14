import AppKit

// Copy and paste of whole slides (the slide list has the focus), also from one file into another.
extension AppDelegate {
    /// ⌘C in the slide list: the selected slides go to the clipboard. The file is not changed.
    @objc func copySelectedSlides() {
        guard let presentation, !busy, !showingRecents else { NSSound.beep(); return }
        canvas.finishEditing(commit: true)
        let rows = selectedSlideRows.isEmpty ? [index] : selectedSlideRows
        do { try SlideClipboard.write(try presentation.exportSlides(rows)) } catch { showError(error) }
    }
    /// ⌘V in the slide list: the copied slides land right below the selected slide and take this file's theme.
    @objc func pasteSlidesAfterSelection() {
        guard presentation != nil, !busy, !showingRecents, let payload = SlideClipboard.read() else { NSSound.beep(); return }
        pasteSlides(payload, after: selectedSlideRows.max() ?? index)
    }
    func pasteSlides(_ payload: SlideClipboard.Payload, after position: Int) {
        guard let presentation, !busy else { return }
        canvas.finishEditing(commit: true)
        let record: Presentation.ImportRecord
        do { record = try presentation.importSlides(payload, after: position) } catch { showError(error); return }
        undo.registerUndo(withTarget: self) { $0.undoPasteSlides(record, payload: payload, after: position) }
        undo.setActionName("Paste Slide")
        showSlideRow(position + 1)
        if record.slidePaths.count > 1 { table.selectRowIndexes(IndexSet(integersIn: (position + 1)...(position + record.slidePaths.count)), byExtendingSelection: false) }
    }
    func undoPasteSlides(_ record: Presentation.ImportRecord, payload: SlideClipboard.Payload, after position: Int) {
        guard let presentation else { return }
        canvas.finishEditing(commit: true)
        do { try presentation.removeImported(record) } catch { showError(error); return }
        undo.registerUndo(withTarget: self) { $0.pasteSlides(payload, after: position) }
        undo.setActionName("Paste Slide")
        showSlideRow(max(0, min(position, presentation.slides.count - 1)))
    }
}
