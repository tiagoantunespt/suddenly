import CoreGraphics
import CoreText
import Foundation

/// How a cover says what the book is called and who wrote it. It only makes a start: every line can be changed afterwards.
public enum TitleStyle: String, Codable, CaseIterable, Sendable {
    /// The big letters of a comic. The others are set like books.
    case comic, classic, elegant, bold, friendly, typed, written

    public var name: String {
        switch self {
        case .typed: "Typewriter"
        case .written: "Handwritten"
        default: rawValue.capitalized
        }
    }

    /// A title in these letters around zero, as large as fits, for somebody to choose by.
    public func sample(_ title: String, in room: CGSize) -> [SoundEffect] {
        let r = CGRect(x: -room.width / 2, y: -room.height / 2, width: room.width, height: room.height)
        var out =
            self == .comic
            ? Comic.lettered(title, in: r)
            : Comic.set(title, letters(light: true), in: r, most: room.height * 0.5, atTop: true).map(\.letters)
        let all = Comic.around(out)
        // Whatever hangs down from the last line has to fit, too.
        let k = min(1, room.height / max(all.height, 1))
        for i in out.indices {
            let at = CGPoint(x: out[i].center.x * k, y: (out[i].center.y - all.midY) * k)
            out[i] = out[i].sized(out[i].size * k)
            out[i].center = at
        }
        return out
    }

    /// The letters a style is made of, for a title with capitals 100 points high.
    struct Letters {
        var title: SoundEffect
        /// For “the” and “of the”, which get smaller lines of their own. nil where they are as large as the rest.
        var small: SoundEffect?
        /// For what comes after a colon, below the title.
        var under: SoundEffect
        var name: SoundEffect
        /// The room between two lines, in parts of their height.
        var gap: CGFloat

        subscript(_ part: Part) -> SoundEffect {
            switch part {
            case .title: title
            case .small: small ?? title
            case .under: under
            case .name: name
            }
        }
    }
    /// What a line on a cover is.
    enum Part: CaseIterable { case title, small, under, name }

    /// `light` letters are for a dark picture.
    func letters(light: Bool) -> Letters {
        func set(
            _ font: String, _ ink: UInt32, bold: Bool = true, caps: Bool = true, spacing: Double = 0, size: Double = 100,
            outline: Ink? = nil
        ) -> SoundEffect {
            SoundEffect(
                text: "", center: .zero, size: size, rotation: 0, shape: .straight, font: font, top: Ink(hex: ink), bottom: Ink(hex: ink),
                outline: outline ?? .black, outlineWidth: outline == nil ? 0 : size * 0.075, halo: nil, depth: 0, allCaps: caps, bold: bold,
                spacing: spacing)
        }
        switch self {
        case .comic:
            // For the spine. In front, a comic has its title in colors.
            let loud = set(LetteringFonts.effectFamily, light ? 0xFFFFFF : 0x15151B, spacing: 0.05)
            return Letters(title: loud, small: nil, under: loud, name: loud, gap: 0.3)
        case .classic:
            let ink: UInt32 = light ? 0xF0E4C8 : 0x26201C
            return Letters(
                title: set("Baskerville", ink, spacing: 0.06), small: set("Baskerville", ink, spacing: 0.1, size: 42),
                under: set("Baskerville", ink, bold: false, caps: false, spacing: 0.02), name: set("Baskerville", ink, spacing: 0.16),
                gap: 0.3)
        case .elegant:
            let ink: UInt32 = light ? 0xFFF6DF : 0x1C1B22
            return Letters(
                title: set("Didot", ink, bold: false, caps: false), small: nil, under: set("Didot", ink, caps: false, spacing: 0.02),
                name: set("Didot", ink, spacing: 0.2), gap: 0.52)
        case .bold:
            let (ink, accent): (UInt32, UInt32) = light ? (0xFFFFFF, 0xFFB43A) : (0x15151B, 0xC5301C)
            return Letters(
                title: set("Futura", ink), small: set("Futura", accent, spacing: 0.08, size: 38),
                under: set("Futura", ink, bold: false, caps: false, spacing: 0.02), name: set("Futura", accent, spacing: 0.12), gap: 0.24)
        case .friendly:
            let (ink, line): (UInt32, UInt32) = light ? (0xFFD94A, 0x1E2547) : (0xE8452F, 0xFFFFFF)
            let quiet = set("Chalkboard SE", light ? 0xFFFFFF : 0x1E2547, caps: false, outline: Ink(hex: light ? line : 0xFFFFFF))
            return Letters(
                title: set("Chalkboard SE", ink, caps: false, outline: Ink(hex: line)), small: nil, under: quiet, name: quiet, gap: 0.5)
        case .typed:
            let ink: UInt32 = light ? 0xF4F1E8 : 0x24221F
            let quiet = set("American Typewriter", ink, bold: false, caps: false)
            return Letters(title: set("American Typewriter", ink, caps: false), small: nil, under: quiet, name: quiet, gap: 0.56)
        case .written:
            let ink: UInt32 = light ? 0xFFFFFF : 0x2A2233
            return Letters(
                title: set("SignPainter", ink, bold: false, caps: false), small: nil, under: set("Avenir Next", ink, caps: false),
                name: set("Avenir Next", ink, spacing: 0.18), gap: 0.36)
        }
    }

    /// What is around letters that would get lost in a picture: something dark around light ones, and the other way around.
    static let glows = [Ink(0.03, 0.04, 0.08, 0.72), Ink(1, 1, 1, 0.72)]

    /// Words a title can spare: they are read along with whatever comes after them.
    private static let little: Set<String> = Set(
        """
        a an the of and or in on to at by from for with into upon o os as um uma de do da dos das e em na nos nas ao aos à às pelo pela para \
        el la los las un una del y al por le les une des du et au aux der das ein eine und von im zum zur il lo gli i di della dei delle
        """.split(separator: " ").map(String.init))
    /// Those that no other little word comes after: “In The Dark” starts with two of them, “The Da Vinci Code” with one.
    private static let articles: Set<String> = Set(
        "a an the o os as um uma el la los las un una le les une der die das ein eine il lo gli i".split(separator: " ").map(String.init))

    /// A title in the parts it is set in: “the” small, “Old Man” large, “and the” small, “Sea” large. What comes after a colon goes below.
    static func parts(_ title: String, small: Bool) -> (lines: [(words: [String], isSmall: Bool)], under: String?) {
        var main = title
        var under: String?
        for mark in [": ", " – ", " — "] {
            guard let r = title.range(of: mark) else { continue }
            let (a, b) = (title[..<r.lowerBound], title[r.upperBound...].trimmingCharacters(in: .whitespaces))
            guard !a.allSatisfy(\.isWhitespace), !b.isEmpty else { continue }
            main = String(a)
            under = b
            break
        }
        let words = main.split(whereSeparator: \.isWhitespace).map(String.init)
        guard small else { return ([(Self.together(words), false)], under) }
        // In the middle of a title, a little word with a capital is part of a name: The Da Vinci Code.
        let shouted = main == main.uppercased()
        let isSmall = words.enumerated().map { i, w in
            guard little.contains(w.lowercased()) else { return false }
            if i == 0 || shouted || w == w.lowercased() { return true }
            let before = words[i - 1].lowercased()
            return i == 1 && little.contains(before) && !articles.contains(before)
        }
        var lines: [(words: [String], isSmall: Bool)] = []
        for (w, s) in zip(words, isSmall) {
            if lines.last?.isSmall == s { lines[lines.count - 1].words.append(w) } else { lines.append((words: [w], isSmall: s)) }
        }
        // Nothing but little words, or so many others that the little ones would get lost between them.
        let large = lines.filter { !$0.isSmall }.map(\.words.count).reduce(0, +)
        guard (1...4).contains(large), lines.count < 6 else { return ([(Self.together(words), false)], under) }
        return (lines, under)
    }

    /// “at the End” in one piece, so that no line ends in “at the”.
    static func together(_ words: [String]) -> [String] {
        var out: [String] = []
        var held: [String] = []
        for w in words {
            held.append(w)
            if little.contains(w.lowercased()), held.count < 4 { continue }
            out.append(held.joined(separator: " "))
            held = []
        }
        guard !held.isEmpty else { return out }
        // Nothing comes after these. They stay with what came before.
        let rest = held.joined(separator: " ")
        if let last = out.popLast() { out.append(last + " " + rest) } else { out = held }
        return out
    }

    /// Words in as few lines as they need, all of them about as long.
    static func evenly(_ words: [String], within room: CGFloat, _ wide: (String) -> CGFloat) -> [String] {
        func broken(_ limit: CGFloat) -> [String] {
            words.reduce(into: [String]()) { lines, w in
                if let last = lines.last, wide(last + " " + w) <= limit { lines[lines.count - 1] = last + " " + w } else { lines.append(w) }
            }
        }
        var lines = broken(room)
        for k in stride(from: 0.95, to: 0.3, by: -0.05) {
            let narrower = broken(room * k)
            guard narrower.count == lines.count else { break }
            lines = narrower
        }
        return lines
    }
}

/// What a page looks like behind some letters: how light its darkest and its lightest parts are there, and most of it, from 0 to 1.
struct Ground {
    var dark: Double, most: Double, light: Double

    init(dark: Double, most: Double, light: Double) {
        self.dark = dark
        self.most = most
        self.light = light
    }
    /// The same color everywhere.
    init(_ ink: Ink) {
        most = Self.luminance(ink.r, ink.g, ink.b)
        (dark, light) = (most, most)
    }

    static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    /// How well letters in this ink can be read on most of it. 1 is not at all, 21 is black on white.
    func contrast(_ ink: Ink) -> Double { Self.contrast(Self.luminance(ink.r, ink.g, ink.b), most) }
    /// And where they can be read worst.
    func worst(_ ink: Ink) -> Double {
        let l = Self.luminance(ink.r, ink.g, ink.b)
        return min(Self.contrast(l, dark), Self.contrast(l, light))
    }
    private static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
}

extension Comic {
    /// A page as it is without any letters, small, to see what they would be in front of.
    func bare(_ page: Page, _ store: AssetStore) -> CGImage? {
        var p = page
        p.elements = p.elements.filter(\.isSticker)
        return Exporter(self, store: store).bitmap(p, scale: 160 / max(size.width, size.height))
    }

    func ground(_ image: CGImage?, _ r: CGRect) -> Ground? {
        let k = image.map { CGFloat($0.width) / size.width } ?? 0
        guard let part = image?.cropping(to: r.applying(CGAffineTransform(scaleX: k, y: k)).integral) else { return nil }
        let all = part.inks().map { Ground.luminance($0.r, $0.g, $0.b) }.sorted()
        guard !all.isEmpty else { return nil }
        // The odd star in a night sky doesn't make it any harder to read.
        return Ground(dark: all[all.count * 8 / 100], most: all[all.count / 2], light: all[min(all.count - 1, all.count * 92 / 100)])
    }

    /// The letters of a style for what is behind them: light ones on a dark picture, dark ones on a light one, with a glow where parts of it
    /// would still swallow them. `whole` is all of the page they are on.
    func suited(_ style: TitleStyle, to g: Ground?, on whole: Ground? = nil) -> TitleStyle.Letters {
        let (light, dark) = (style.letters(light: true), style.letters(light: false))
        guard let g else { return light }
        // Where both need a glow, one that is dark on a light page or light on a dark one would be the first thing anybody sees.
        let torn = max(g.worst(light.title.top), g.worst(dark.title.top)) < 3
        let deciding = torn ? whole ?? g : g
        let isLight = deciding.contrast(light.title.top) >= deciding.contrast(dark.title.top)
        var out = isLight ? light : dark
        func legible(_ e: SoundEffect, _ enough: Double) -> SoundEffect {
            var e = e
            // Letters with a line around them can be read on anything.
            guard e.outlineWidth == 0 else { return e }
            // A second color is only worth having while it can be told from the picture.
            if g.contrast(e.top) < enough, g.contrast(out.title.top) > g.contrast(e.top) {
                (e.top, e.bottom) = (out.title.top, out.title.top)
            }
            if g.worst(e.top) < enough {
                e.halo = isLight ? TitleStyle.glows[0] : TitleStyle.glows[1]
                e.glows = true
            }
            return e
        }
        out.small = out.small.map { legible($0, 3) }
        out.under = legible(out.under, 4)
        out.name = legible(out.name, 4)
        out.title = legible(out.title, 3)
        return out
    }

    /// A title set like a book's: one line below the other, as large as fits, with the last one at the end of the room unless it is `atTop`.
    static func set(_ title: String, _ k: TitleStyle.Letters, in room: CGRect, most: CGFloat, atTop: Bool) -> [(
        letters: SoundEffect, part: TitleStyle.Part
    )] {
        let (parts, under) = TitleStyle.parts(title, small: k.small != nil)
        guard parts.contains(where: { !$0.words.isEmpty }) else { return [] }
        let small = k.small ?? k.title
        /// How wide some words are, for letters one point high.
        func wide(_ s: String, _ like: SoundEffect) -> CGFloat {
            var e = like
            e.text = s
            e.size = 100
            return EffectArt.width(e) / 100
        }
        let space = wide("n n", k.title) - wide("nn", k.title)
        let widths = parts.map { p in p.words.map { wide($0, p.isSmall ? small : k.title) } }
        let smaller = small.size / k.title.size

        func broken(_ limit: CGFloat) -> [(text: String, isSmall: Bool, wide: CGFloat)] {
            zip(parts, widths).flatMap { p, w -> [(String, Bool, CGFloat)] in
                guard !p.isSmall else {
                    let text = p.words.joined(separator: " ")
                    return [(text, true, wide(text, small) * smaller)]
                }
                var out: [(String, Bool, CGFloat)] = []
                for (word, x) in zip(p.words, w) {
                    if let last = out.last, last.2 + space + x <= limit + 0.001 {
                        out[out.count - 1] = (last.0 + " " + word, false, last.2 + space + x)
                    } else {
                        out.append((word, false, x))
                    }
                }
                return out
            }
        }
        func high(_ lines: [(text: String, isSmall: Bool, wide: CGFloat)]) -> CGFloat {
            let h = lines.map { $0.isSmall ? smaller : 1 }
            return h.reduce(0, +) + zip(h, h.dropFirst()).reduce(0) { $0 + ($1.0 + $1.1) / 2 * k.gap }
        }

        // What comes after the colon is small and below, as wide as a few lines of it need.
        var below: [SoundEffect] = []
        var underHeight: CGFloat = 0
        if let under {
            let size = room.height * 0.075
            let words = TitleStyle.together(under.split(whereSeparator: \.isWhitespace).map(String.init))
            let lines = TitleStyle.evenly(words, within: room.width * 0.92 / size) { wide($0, k.under) }
            let fits = min(1, room.width / max(1, (lines.map { wide($0, k.under) }.max() ?? 0) * size))
            below = lines.map { t in
                var e = k.under
                e.text = t
                e.size = size * fits
                return e
            }
            underHeight = below.reduce(size * 1.1) { $0 + $1.size * 1.6 }
        }

        // Every way to break it that makes a difference: as wide as some of the words in a row are. Little words have lines of their own.
        var limits = Set<CGFloat>()
        let large = zip(parts, widths).filter { !$0.0.isSmall }.map(\.1)
        for w in large {
            for a in w.indices { for b in a..<w.count { limits.insert(w[a...b].reduce(0, +) + space * CGFloat(b - a)) } }
        }
        let widest = large.flatMap { $0 }.max() ?? 0
        var best: (size: CGFloat, lines: [(text: String, isSmall: Bool, wide: CGFloat)])?
        for limit in limits.sorted().reversed() where limit >= widest - 0.001 {
            let lines = broken(limit)
            let size = min(room.width / max(lines.map(\.wide).max() ?? 1, 0.1), (room.height - underHeight) / high(lines), most)
            if size > (best?.size ?? 0) * 1.02 { best = (size, lines) }
        }
        guard let best, best.size > 0 else { return [] }

        let tall = high(best.lines) * best.size + underHeight
        let spare = min((room.height - tall) * 0.4, room.height * 0.16)
        var y = atTop ? room.minY + max(0, spare) : room.maxY - tall
        var out: [(letters: SoundEffect, part: TitleStyle.Part)] = []
        func put(_ like: SoundEffect, _ text: String, _ size: CGFloat, _ part: TitleStyle.Part) {
            var e = like.sized(size)
            e.id = UUID()
            e.text = text
            // Lines stand on their baselines, whatever hangs down from them.
            e.center = CGPoint(x: room.midX, y: y + size - EffectArt(e).baseline)
            out.append((e, part))
        }
        for (i, line) in best.lines.enumerated() {
            let size = best.size * (line.isSmall ? smaller : 1)
            if i > 0 { y += (size + best.size * (best.lines[i - 1].isSmall ? smaller : 1)) / 2 * k.gap }
            put(line.isSmall ? small : k.title, line.text, size, line.isSmall ? .small : .title)
            y += size
        }
        if let first = below.first { y += first.size * 1.6 }
        for e in below {
            put(k.under, e.text, e.size, .under)
            y += e.size * 1.6
        }
        // At the bottom of a page there is an edge below, which nothing may hang over.
        let over = atTop ? 0 : around(out.map(\.letters)).maxY - room.maxY - room.height * 0.06
        if over > 0 { for i in out.indices { out[i].letters.center.y -= over } }
        return out
    }

    /// The room that some letters take up together.
    static func around(_ letters: [SoundEffect]) -> CGRect {
        letters.reduce(CGRect.null) { $0.union(EffectArt($1).bounds.offsetBy(dx: $1.center.x, dy: $1.center.y)) }
    }
}

extension CGImage {
    /// The colors in a small picture, or in a small copy of a large one.
    func inks(most: Int = 160) -> [Ink] {
        let k = min(1, CGFloat(most) / CGFloat(max(width, height, 1)))
        let (w, h) = (max(1, Int(CGFloat(width) * k)), max(1, Int(CGFloat(height) * k)))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard
                let c = CGContext(
                    data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            c.interpolationQuality = .medium
            c.draw(self, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return [] }
        return stride(from: 0, to: pixels.count, by: 4).map {
            Ink(Double(pixels[$0]) / 255, Double(pixels[$0 + 1]) / 255, Double(pixels[$0 + 2]) / 255)
        }
    }
}

extension Ink {
    /// The color somebody would name if they had to say which one a picture has: the one there is most of, and rather a real one than a gray.
    /// The average of a blue and an orange is neither.
    init?(mostOf image: CGImage) {
        /// In steps coarse enough that a sky counts as one color.
        struct Bin: Hashable { var r: Int, g: Int, b: Int }
        var bins: [Bin: [Ink]] = [:]
        for i in image.inks() { bins[Bin(r: Int(i.r * 7.99), g: Int(i.g * 7.99), b: Int(i.b * 7.99)), default: []].append(i) }
        var best: (score: Double, ink: Ink)?
        // In order, so that the same picture always gets the same color.
        for bin in bins.keys.sorted(by: { ($0.r, $0.g, $0.b) < ($1.r, $1.g, $1.b) }) {
            // With what is next to it, since a color can lie right between two steps.
            var all: [Ink] = []
            for r in -1...1 { for g in -1...1 { for b in -1...1 { all += bins[Bin(r: bin.r + r, g: bin.g + g, b: bin.b + b)] ?? [] } } }
            let n = Double(all.count)
            let ink = Ink(all.map(\.r).reduce(0, +) / n, all.map(\.g).reduce(0, +) / n, all.map(\.b).reduce(0, +) / n)
            let score = n * (0.5 + max(ink.r, ink.g, ink.b) - min(ink.r, ink.g, ink.b))
            if score > best?.score ?? 0 { best = (score, ink) }
        }
        guard let best else { return nil }
        self = best.ink
    }
}

extension SoundEffect {
    /// The same letters in another size, with everything around them to match.
    func sized(_ to: Double) -> SoundEffect {
        var e = self
        let k = to / max(size, 1)
        e.size = to
        e.outlineWidth *= k
        e.depth *= k
        return e
    }
}
