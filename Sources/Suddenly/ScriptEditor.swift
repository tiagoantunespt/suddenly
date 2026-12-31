import AppKit
import ComicCore
import SwiftUI

/// The script as plain text, with its pages, panels and speakers picked out the way they will be read.
struct ScriptEditor: NSViewRepresentable {
    @ObservedObject var editor: Editor

    func makeCoordinator() -> Coordinator { Coordinator(editor) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let text = scroll.documentView as! NSTextView
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        text.drawsBackground = false
        text.isRichText = false
        text.usesFindBar = true
        // The document keeps its own history, so script edits undo in step with everything else.
        text.allowsUndo = false
        text.textContainerInset = NSSize(width: 9, height: 6)
        text.setAccessibilityLabel("Script")
        text.string = editor.comic.script
        text.delegate = context.coordinator
        context.coordinator.style(text)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let text = scroll.documentView as! NSTextView
        context.coordinator.editor = editor
        guard text.string != editor.comic.script, !text.hasMarkedText() else { return }
        context.coordinator.isLoading = true
        let at = text.selectedRange().location
        text.string = editor.comic.script
        text.setSelectedRange(NSRange(location: min(at, (text.string as NSString).length), length: 0))
        context.coordinator.style(text)
        context.coordinator.isLoading = false
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var editor: Editor, isLoading = false
        private var marks: [ScriptMark] = []

        init(_ editor: Editor) { self.editor = editor }

        func textDidChange(_ n: Notification) {
            guard let text = n.object as? NSTextView, !text.hasMarkedText() else { return }
            style(text)
            let words = text.string
            editor.change("Edit Script", merge: "script") { $0.script = words }
        }

        /// The page being written is the page on show.
        func textViewDidChangeSelection(_ n: Notification) {
            guard !isLoading, let text = n.object as? NSTextView, text.window?.firstResponder === text else { return }
            let at = text.selectedRange().location
            let page = marks.filter { $0.kind == .page && $0.range.location <= at }.count - 1
            if editor.plan != nil {
                if page >= 0, page != Guide.shared.page { Guide.shared.page = page }
                return
            }
            let story = editor.comic.story
            if story.indices.contains(page), story[page] != editor.pageIndex { editor.pageIndex = story[page] }
        }

        func style(_ text: NSTextView) {
            guard let storage = text.textStorage else { return }
            marks = Script.marks(in: text.string)
            let size: CGFloat = 12.5
            func para(_ before: CGFloat, indent: CGFloat = 0) -> NSParagraphStyle {
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 2.5
                p.paragraphSpacingBefore = before
                p.headIndent = indent
                return p
            }
            let base: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.labelColor, .paragraphStyle: para(3, indent: 10),
            ]
            text.typingAttributes = base
            storage.beginEditing()
            storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
            for m in marks {
                let line = (text.string as NSString).paragraphRange(for: m.range)
                switch m.kind {
                case .title:
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: 15, weight: .bold), .paragraphStyle: para(0)], range: m.range)
                case .page:
                    storage.addAttributes(
                        [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.labelColor], range: m.range)
                    storage.addAttribute(.paragraphStyle, value: para(12), range: line)
                case .panel:
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: size, weight: .semibold)], range: m.range)
                    storage.addAttribute(.paragraphStyle, value: para(9), range: line)
                case .description: storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: m.range)
                case .speaker:
                    storage.addAttributes(
                        [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.cue], range: m.range)
                case .caption:
                    storage.addAttributes(
                        [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.captionCue], range: m.range)
                case .effect:
                    storage.addAttributes(
                        [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.effectCue], range: m.range)
                case .stress:
                    storage.addAttribute(
                        .font,
                        value: NSFontManager.shared.convert(.systemFont(ofSize: size, weight: .semibold), toHaveTrait: .italicFontMask),
                        range: m.range)
                }
            }
            storage.endEditing()
        }
    }
}

/// Darker on paper, lighter at night, so small words stay readable on both.
extension NSColor {
    private static func pair(_ day: NSColor, _ night: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day }
    }
    static let cue = pair(
        NSColor(srgbRed: 0.02, green: 0.40, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.42, green: 0.78, blue: 0.97, alpha: 1))
    static let captionCue = pair(
        NSColor(srgbRed: 0.54, green: 0.36, blue: 0.00, alpha: 1), NSColor(srgbRed: 0.98, green: 0.80, blue: 0.32, alpha: 1))
    static let effectCue = pair(
        NSColor(srgbRed: 0.76, green: 0.14, blue: 0.08, alpha: 1), NSColor(srgbRed: 1.00, green: 0.55, blue: 0.45, alpha: 1))
}
