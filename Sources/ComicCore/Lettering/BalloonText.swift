import AppKit
import CoreText

/// Text broken into lines that suit the shape around it.
public struct BalloonText {
    public struct Line {
        public var line: CTLine
        public var width: CGFloat
        public var center: CGFloat
        /// For each character drawn, and one past the last, its position in the balloon's own text (UTF-16).
        var source: [Int]
    }

    public var lines: [Line] = []
    /// Size of the balloon body (without its tail).
    public var body: CGSize = .zero
    public var capHeight: CGFloat = 0
    public var fontSize: CGFloat = 0

    private struct Word {
        var text: NSAttributedString
        var width: CGFloat
        var endsLine: Bool
        var source: [Int] = []
    }

    public init(_ balloon: Balloon, style: ComicStyle) {
        // What a storybook tells is set like a book. Everything else in it is lettered like a comic.
        let book = balloon.kind == .plain ? style.storybook : nil
        let family = balloon.font ?? book?.font ?? style.letteringFont
        var size = (book?.size ?? style.letteringSize) * balloon.scale
        var bold = false
        var italic = false
        switch balloon.kind {
        case .shout:
            size *= 1.18
            bold = true
        case .whisper: size *= 0.86
        case .thought: italic = false
        case .electric: italic = true
        case .caption, .speech, .plain: break
        }
        fontSize = size
        let plain = LetteringFonts.font(family, size: size, bold: bold, italic: italic)
        let strong = LetteringFonts.font(family, size: size, bold: true, italic: true)
        capHeight = CTFontGetCapHeight(plain)
        let color = (balloon.textColor ?? (balloon.kind == .whisper ? Ink(hex: 0x5A5A66) : .black)).cgColor
        // Plain words in a font of their own are somebody's prose, on the back of a book for one.
        let isProse = book != nil || balloon.kind == .plain && balloon.font != nil
        let caps = !isProse && style.allCaps || LetteringFonts.hasAlternates(family)
        let words = Self.words(
            balloon.text, plain: plain, strong: strong, color: color, caps: caps, alternates: LetteringFonts.hasAlternates(family))
        let space = CGFloat(
            CTLineGetTypographicBounds(
                CTLineCreateWithAttributedString(NSAttributedString(string: " ", attributes: [.font: plain])), nil, nil, nil))
        // Small letters have parts that hang down, so their lines need more air.
        let leading = size * (balloon.kind == .plain && !caps ? 1.36 : 1.1)
        guard !words.isEmpty else {
            body = CGSize(width: size * 3.4, height: size * 2.2)
            return
        }

        if !balloon.kind.isSaid {
            let longest = words.map(\.width).max()!
            let total = words.reduce(0) { $0 + $1.width + space }
            let wrap = max(
                longest, balloon.width.map { CGFloat($0) - size * 1.5 } ?? min(total, max(size * 14, sqrt(total * leading * 3.6))))
            if balloon.kind == .plain {
                place(Self.even(words, space: space, width: wrap), words, space, leading, paragraph: leading * 0.5)
            } else {
                place(Self.greedy(words, space: space, width: wrap), words, space, leading)
            }
            let widest = lines.map(\.width).max() ?? 0
            let down = (lines.last?.center ?? 0) - (lines.first?.center ?? 0)
            body = CGSize(width: widest + size * 1.5, height: down + capHeight + size * 1.25)
            return
        }

        // Try every sensible number of lines and keep the best-looking balloon.
        var best: (score: CGFloat, breaks: [Range<Int>], size: CGSize)?
        let forced = words.dropLast().contains { $0.endsLine }
        let counts = forced ? 1...1 : 1...min(words.count, 11)
        for n in counts {
            let breaks = forced ? Self.forcedBreaks(words) : Self.lens(words, space: space, lines: n)
            guard let breaks else { continue }
            let widths = breaks.map { r in words[r].reduce(0) { $0 + $1.width } + space * CGFloat(r.count - 1) }
            let fit = Self.fit(widths, leading: leading, cap: capHeight, size: size, kind: balloon.kind)
            var score: CGFloat
            if let wanted = balloon.width {
                score = abs(fit.width - CGFloat(wanted))
            } else {
                let ratio = fit.width / fit.height
                score = fit.width * fit.height * (1 + max(0, 1.35 / ratio - 1) * 1.3 + max(0, ratio / 2.2 - 1) * 1.1)
            }
            if breaks.count > 1, widths.last! < widths.max()! * 0.3 { score *= 1.12 }
            if best == nil || score < best!.score { best = (score, breaks, fit) }
        }
        if let best {
            place(best.breaks, words, space, leading)
            body = best.size
        }
    }

    /// Where the insertion point goes for a position in the balloon's text, measured from the balloon's center.
    public func caret(at position: Int, leftAligned: Bool = false) -> CGPoint {
        guard let last = lines.last else { return .zero }
        let l = lines.first { $0.source.last! >= position } ?? last
        let k = l.source.firstIndex { $0 >= position } ?? l.source.count - 1
        let extra = position > l.source.last! ? CGFloat(position - l.source.last!) * fontSize * 0.3 : 0
        return CGPoint(x: left(l, leftAligned) + CTLineGetOffsetForStringIndex(l.line, k, nil) + extra, y: l.center)
    }

    /// The position in the balloon's text nearest to a point measured from the balloon's center.
    public func position(near p: CGPoint, leftAligned: Bool = false) -> Int {
        guard let l = lines.min(by: { abs($0.center - p.y) < abs($1.center - p.y) }) else { return 0 }
        let k = CTLineGetStringIndexForPosition(l.line, CGPoint(x: p.x - left(l, leftAligned), y: 0))
        return l.source[max(0, min(k, l.source.count - 1))]
    }

    private func left(_ l: Line, _ leftAligned: Bool) -> CGFloat { leftAligned ? fontSize * 0.75 - body.width / 2 : -l.width / 2 }

    /// `paragraph` is what comes on top of `leading` where the text itself starts a new line.
    private mutating func place(
        _ breaks: [Range<Int>], _ words: [Word], _ space: CGFloat, _ leading: CGFloat, paragraph: CGFloat = 0
    ) {
        var down: [CGFloat] = [0]
        for r in breaks.dropLast() { down.append(down.last! + leading + (r.last.map { words[$0].endsLine } == true ? paragraph : 0)) }
        let top = -down.last! / 2
        for (i, r) in breaks.enumerated() where !r.isEmpty {
            let s = NSMutableAttributedString()
            var source: [Int] = []
            for w in words[r] {
                if s.length > 0 {
                    s.append(NSAttributedString(string: " ", attributes: w.text.attributes(at: 0, effectiveRange: nil)))
                    source.append((source.last ?? 0) + 1)
                }
                s.append(w.text)
                source += w.source
            }
            source.append((source.last ?? -1) + 1)
            let line = CTLineCreateWithAttributedString(s)
            lines.append(
                Line(
                    line: line, width: CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), center: top + down[i],
                    source: source))
        }
    }

    private static func words(_ text: String, plain: CTFont, strong: CTFont, color: CGColor, caps: Bool, alternates: Bool) -> [Word] {
        let runs = LetteringRules.runs(text)
        let joined = runs.map(\.text).joined()
        let shown = caps ? LetteringRules.capitals(joined, alternates: alternates) : joined
        // Case can change the number of characters (ß becomes SS); fall back to styling run by run.
        let s = NSMutableAttributedString()
        if (shown as NSString).length == (joined as NSString).length {
            s.append(
                NSAttributedString(
                    string: shown, attributes: [.font: plain, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
            var at = 0
            for r in runs {
                let n = (r.text as NSString).length
                if r.stressed { s.addAttribute(.font, value: strong, range: NSRange(location: at, length: n)) }
                at += n
            }
        } else {
            for r in runs {
                let t = caps ? LetteringRules.capitals(r.text, alternates: alternates) : r.text
                s.append(
                    NSAttributedString(
                        string: t,
                        attributes: [
                            .font: r.stressed ? strong : plain, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
                        ]))
            }
        }
        var out: [Word] = []
        let ns = s.string as NSString
        let places = LetteringRules.positions(text)
        var i = 0
        while i < ns.length {
            var j = i
            while j < ns.length, !CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(ns.character(at: j)) ?? "a") { j += 1 }
            if j > i {
                let piece = s.attributedSubstring(from: NSRange(location: i, length: j - i))
                let w = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(piece), nil, nil, nil))
                out.append(
                    Word(
                        text: piece, width: w, endsLine: false,
                        source: (i..<j).map { places.isEmpty ? 0 : places[min($0, places.count - 1)] }))
            }
            if j < ns.length, ns.character(at: j) == 10, !out.isEmpty { out[out.count - 1].endsLine = true }
            i = j + 1
        }
        return out
    }

    private static func greedy(_ words: [Word], space: CGFloat, width: CGFloat) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start = 0
        var used: CGFloat = 0
        for (i, w) in words.enumerated() {
            if i > start, used + space + w.width > width {
                out.append(start..<i)
                start = i
                used = w.width
            } else {
                used += (i == start ? 0 : space) + w.width
            }
            if w.endsLine {
                out.append(start..<(i + 1))
                start = i + 1
                used = 0
            }
        }
        if start < words.count { out.append(start..<words.count) }
        return out
    }

    /// As few lines as fit, every paragraph as even as it goes, so that no word is left on a line of its own.
    private static func even(_ words: [Word], space: CGFloat, width: CGFloat) -> [Range<Int>] {
        forcedBreaks(words).flatMap { r -> [Range<Int>] in
            let part = Array(words[r])
            let n = greedy(part, space: space, width: width).count
            var low = part.map(\.width).max() ?? 0
            var high = max(width, low)
            for _ in 0..<12 where n > 1 {
                let middle = (low + high) / 2
                if greedy(part, space: space, width: middle).count > n { low = middle } else { high = middle }
            }
            return greedy(part, space: space, width: high).map { $0.lowerBound + r.lowerBound..<$0.upperBound + r.lowerBound }
        }
    }

    private static func forcedBreaks(_ words: [Word]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var start = 0
        for (i, w) in words.enumerated() where w.endsLine || i == words.count - 1 {
            out.append(start..<(i + 1))
            start = i + 1
        }
        return out
    }

    /// Breaks words into exactly `n` lines, wide in the middle and narrow at both ends.
    private static func lens(_ words: [Word], space: CGFloat, lines n: Int) -> [Range<Int>]? {
        guard n <= words.count else { return nil }
        if n == 1 { return [0..<words.count] }
        let profile = (0..<n).map { i -> CGFloat in
            let y = ((CGFloat(i) + 0.5) / CGFloat(n) * 2 - 1) * 0.86
            return sqrt(1 - y * y)
        }
        var sums: [CGFloat] = [0]
        for w in words { sums.append(sums.last! + w.width + space) }
        let width = { (a: Int, b: Int) in sums[b] - sums[a] - space }
        let target = (sums.last! - space * CGFloat(n)) / profile.reduce(0, +)
        var cost = [[CGFloat]](repeating: [CGFloat](repeating: .infinity, count: words.count + 1), count: n + 1)
        var from = [[Int]](repeating: [Int](repeating: 0, count: words.count + 1), count: n + 1)
        cost[0][0] = 0
        for k in 1...n {
            for end in k...(words.count - (n - k)) {
                for start in (k - 1)..<end where cost[k - 1][start].isFinite {
                    let d = width(start, end) - target * profile[k - 1]
                    let c = cost[k - 1][start] + d * d * (d > 0 ? 1.4 : 1)
                    if c < cost[k][end] {
                        cost[k][end] = c
                        from[k][end] = start
                    }
                }
            }
        }
        guard cost[n][words.count].isFinite else { return nil }
        var out: [Range<Int>] = []
        var end = words.count
        for k in stride(from: n, to: 0, by: -1) {
            out.insert(from[k][end]..<end, at: 0)
            end = from[k][end]
        }
        return out
    }

    /// The smallest balloon of this kind that leaves air around every line.
    private static func fit(_ widths: [CGFloat], leading: CGFloat, cap: CGFloat, size: CGFloat, kind: Balloon.Kind) -> CGSize {
        let height = CGFloat(widths.count - 1) * leading + cap
        if kind == .electric { return CGSize(width: widths.max()! + size * 2.1, height: height + size * 1.7) }
        let p = BalloonShape.squareness
        let air = size * 0.62
        var best = CGSize.zero
        var bestArea = CGFloat.infinity
        for k in stride(from: CGFloat(1.0), through: 1.7, by: 0.06) {
            let b = (height / 2 + size * 0.66) * k
            var a: CGFloat = 0
            for (i, w) in widths.enumerated() {
                let mid = -height / 2 + cap / 2 + CGFloat(i) * leading
                let y = abs(mid) + cap / 2 + size * 0.1
                guard y < b else {
                    a = .infinity
                    break
                }
                a = max(a, (w / 2 + air) / pow(1 - pow(y / b, p), 1 / p))
            }
            let area = a * b * (1 + max(0, (b * 1.15) / a - 1))
            if area < bestArea {
                bestArea = area
                best = CGSize(width: a * 2, height: b * 2)
            }
        }
        switch kind {
        case .shout: return CGSize(width: best.width * 1.06, height: best.height * 1.1)
        case .thought: return CGSize(width: best.width * 1.04, height: best.height * 1.06)
        default: return best
        }
    }
}
