import CoreGraphics
import Foundation
import PDFKit

extension PDFPage {
    /// Where some words are on the page, line by line, measured the way PDFs are. Only letters and numbers count, as for `Manuscript.Index`.
    /// Of words that run over from one page to the next, those on this one.
    public func lines(saying passage: String) -> [CGRect] {
        let text = (string ?? "") as NSString
        // What is on the page without anything in between, and where every letter of it came from.
        var bare: [UnicodeScalar] = []
        var from: [Int] = []
        var at = 0
        for c in text as String {
            for u in c.lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(u) {
                bare.append(u)
                from.append(at)
            }
            at += c.utf16.count
        }
        func place(_ words: some StringProtocol) -> NSRange? {
            let w = Array(words.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
            guard w.count > 7 else { return nil }
            func range(_ a: Int, _ n: Int) -> NSRange { NSRange(location: from[a], length: from[a + n - 1] - from[a] + 1) }
            if bare.count >= w.count {
                for a in 0...(bare.count - w.count) where bare[a] == w[0] && bare[a..<(a + w.count)].elementsEqual(w) {
                    return range(a, w.count)
                }
            }
            // The page may end in the middle of them, or start there, but for its number and what is above every page.
            for n in stride(from: min(w.count, bare.count), to: 11, by: -1) {
                for k in 0...min(60, bare.count - n) {
                    let a = bare.count - n - k
                    if bare[a] == w[0], bare[a..<(a + n)].elementsEqual(w.prefix(n)) { return range(a, n) }
                    if bare[k] == w[w.count - n], bare[k..<(k + n)].elementsEqual(w.suffix(n)) { return range(k, n) }
                }
            }
            return nil
        }
        return passage.replacingOccurrences(of: "...", with: "…").split(separator: "…").compactMap(place)
            .flatMap { selection(for: $0)?.selectionsByLine() ?? [] }.map { $0.bounds(for: self) }.filter { $0.width > 1 && $0.height > 1 }
    }

    /// Draws the page into a rectangle of a context whose y goes up, with some of its words marked the way people do that in books.
    public func draw(marking passage: String, in ctx: CGContext, _ rect: CGRect) {
        let box = bounds(for: .trimBox)
        let isTurned = rotation % 180 != 0
        let size = isTurned ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width / size.width, y: rect.height / size.height)
        ctx.saveGState()
        draw(with: .trimBox, to: ctx)
        ctx.restoreGState()
        // Over the words and not under them: some pages are painted white first.
        ctx.setBlendMode(.multiply)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0.86, blue: 0.2, alpha: 1))
        ctx.concatenate(transform(for: .trimBox))
        for r in lines(saying: passage) { ctx.fill(r.insetBy(dx: -2, dy: -0.5)) }
        ctx.restoreGState()
    }
}
