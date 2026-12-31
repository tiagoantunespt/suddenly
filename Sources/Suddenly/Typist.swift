import AppKit

/// An invisible text view that does the typing (selection, dictation, accents, input methods, spelling)
/// while the canvas draws the words where they belong, inside the balloon.
final class Typist: NSTextView {
    var changed: (() -> Void)?
    var selected: (() -> Void)?
    var finished: (() -> Void)?
    var caretRect: (() -> NSRect)?
    var moveLine: ((Int) -> Int?)?

    static func make() -> Typist {
        let t = Typist(frame: NSRect(x: 0, y: 0, width: 4000, height: 40))
        t.isRichText = false
        t.allowsUndo = false
        t.alphaValue = 0
        t.isAutomaticQuoteSubstitutionEnabled = true
        t.isAutomaticDashSubstitutionEnabled = true
        t.isContinuousSpellCheckingEnabled = false
        t.setAccessibilityLabel("Words")
        return t
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func didChangeText() {
        super.didChangeText()
        changed?()
    }
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        selected?()
    }

    override func insertNewline(_ sender: Any?) { finished?() }
    override func insertTab(_ sender: Any?) { finished?() }
    override func cancelOperation(_ sender: Any?) { finished?() }
    override func insertLineBreak(_ sender: Any?) { insertText("\n", replacementRange: selectedRange()) }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { insertText("\n", replacementRange: selectedRange()) }
    override func moveUp(_ sender: Any?) { if let p = moveLine?(-1) { setSelectedRange(NSRange(location: p, length: 0)) } }
    override func moveDown(_ sender: Any?) { if let p = moveLine?(1) { setSelectedRange(NSRange(location: p, length: 0)) } }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { finished?() }
        return ok
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == .command, let c = event.charactersIgnoringModifiers {
            if c == "\r" {
                finished?()
                return true
            }
            if c == "i" || c == "b" {
                stress()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Wraps the selection, or the word at the insertion point, in stars, or takes them away.
    func stress() {
        let s = string as NSString
        var r = selectedRange()
        if r.length == 0 { r = selectionRange(forProposedRange: r, granularity: .selectByWord) }
        guard r.length > 0, !s.substring(with: r).trimmingCharacters(in: .whitespaces).isEmpty else { return }
        while r.length > 0, s.character(at: r.location + r.length - 1) == 32 { r.length -= 1 }
        let hasStars =
            r.location > 0 && NSMaxRange(r) < s.length && s.character(at: r.location - 1) == 42 && s.character(at: NSMaxRange(r)) == 42
        let whole = hasStars ? NSRange(location: r.location - 1, length: r.length + 2) : r
        let text = hasStars ? s.substring(with: r) : "*" + s.substring(with: r).replacingOccurrences(of: "*", with: "") + "*"
        insertText(text, replacementRange: whole)
        setSelectedRange(NSRange(location: whole.location + (hasStars ? 0 : 1), length: r.length))
    }

    override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let r = caretRect?(), let w = window else { return super.firstRect(forCharacterRange: range, actualRange: actualRange) }
        return w.convertToScreen(r)
    }
}
