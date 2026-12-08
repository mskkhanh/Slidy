#if DEBUG
import AppKit

extension Verification {
    /// Slide background and text color edits: light to dark, dark to light, a custom color, a fill-owning shape left alone, save and reopen.
    static func slideColorsCheck(path: String, output: URL) throws {
        let copy = output.appendingPathComponent("colors.pptx")
        try? FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: copy)
        let document = try Presentation(url: copy)
        func variety(_ slide: Slide) -> Int { Set(slide.tree.descendants("rPr").compactMap { document.color($0.child("solidFill"))?.hex }).count }
        guard let slide = document.slides.filter({ SlideInk.luminance($0.background) > 0.8 && $0.items.contains { !$0.text.isEmpty && !$0.inherited } }).max(by: { variety($0) < variety($1) }) else { throw AppError.message("Colors: no light slide with text") }
        func runColors() -> [String] { slide.tree.descendants("rPr").compactMap { document.color($0.child("solidFill"))?.hex } }
        func fillOf(_ node: XMLElement) -> String? { document.color(node.child("solidFill"))?.hex }
        let before = runColors()
        document.setBackground(NSColor(hex: "1E3A8A"), of: slide); document.recolorText(of: slide, .auto)
        try document.reparse(slide)
        guard slide.background.hex == "1E3A8A" else { throw AppError.message("Colors: background not applied") }
        let dark = runColors()
        let owned = slide.tree.descendants("sp").filter { $0.child("spPr")?.child("solidFill") != nil }
        let ownedRuns = owned.flatMap { $0.descendants("rPr") }.compactMap { fillOf($0) }
        guard dark.count == before.count, !dark.isEmpty else { throw AppError.message("Colors: run count changed") }
        for (index, node) in slide.tree.descendants("rPr").enumerated() where fillOf(node) != nil {
            let onOwnFill = owned.contains { $0.descendants("rPr").contains { $0 === node } }
            if !onOwnFill { guard SlideInk.contrast(document.color(node.child("solidFill"))!, slide.background) >= 3 else { throw AppError.message("Colors: text \(index) unreadable on dark: \(fillOf(node)!)") } }
        }
        print("Colors light→dark: \(Set(before).sorted()) → \(Set(dark).sorted()); \(ownedRuns.count) runs on their own fill kept")
        document.setBackground(NSColor(hex: "FBF8F1"), of: slide); document.recolorText(of: slide, .auto)
        try document.reparse(slide)
        let back = runColors()
        print("Colors dark→light: \(Set(back).sorted())")
        document.recolorText(of: slide, .custom(NSColor(hex: "123456")))
        guard slide.tree.descendants("rPr").filter({ node in !owned.contains { $0.descendants("rPr").contains { $0 === node } } }).allSatisfy({ fillOf($0) == "123456" }) else { throw AppError.message("Colors: custom color not applied") }
        try document.save(to: output.appendingPathComponent("colors-saved.pptx"))
        let reopened = try Presentation(url: output.appendingPathComponent("colors-saved.pptx"))
        guard reopened.slides[document.slides.firstIndex { $0 === slide }!].background.hex == "FBF8F1" else { throw AppError.message("Colors: background did not survive saving") }
        print("PASS slide colors")
    }
}
#endif
