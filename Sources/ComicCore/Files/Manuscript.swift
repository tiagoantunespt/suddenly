import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// A book somebody wrote, as far as it has to be known to whoever makes pictures for it. It is read from a PDF, and never leaves this Mac from here.
public struct Manuscript: Equatable, Sendable {
    public struct Chapter: Equatable, Sendable {
        public var name: String
        /// Counted from 1 through the file.
        public var page: Int
    }

    public enum Failure: LocalizedError {
        case missing(String), notPDF(String), locked, noWords
        public var errorDescription: String? {
            switch self {
            case .missing(let path): "There is nothing at \(path)."
            case .notPDF(let name): "\(name) isn’t a PDF. Every app that books are written in can save one."
            case .locked: "This PDF needs a password. Save the book again without one."
            case .noWords:
                "There are no words in this PDF, only pictures of pages, as from a scanner. Save the book as a PDF from the app it was written in."
            }
        }
    }

    /// What its title page says, or the file about itself. Often neither does.
    public var title: String?, author: String?
    /// What most of its pages measure.
    public var size: PageSize
    /// What every page says, without its number or whatever is repeated at the top and the bottom of all of them.
    public var pages: [String]
    public var chapters: [Chapter]
    /// How far a page is into the file when it has a 1 on it, less one. nil when pages have no numbers, or make no sense.
    public var numbersStartAfter: Int?
    public var words: Int { pages.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count } }

    init(
        title: String? = nil, author: String? = nil, size: PageSize, pages: [String], chapters: [Chapter] = [],
        numbersStartAfter: Int? = nil
    ) {
        self.title = title
        self.author = author
        self.size = size
        self.pages = pages
        self.chapters = chapters
        self.numbersStartAfter = numbersStartAfter
    }

    public init(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.missing(url.path) }
        guard let pdf = PDFDocument(url: url), pdf.pageCount > 0 else { throw Failure.notPDF(url.lastPathComponent) }
        guard !pdf.isLocked else { throw Failure.locked }

        func said(_ key: PDFDocumentAttribute) -> String? {
            (pdf.documentAttributes?[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
        var sizes: [PageSize: Int] = [:]
        var printed: [[String]] = []
        var indented: [Set<String>] = []
        for i in 0..<pdf.pageCount {
            guard let page = pdf.page(at: i) else { continue }
            let box = page.bounds(for: .trimBox)
            let isTurned = page.rotation % 180 != 0
            let (w, h) = isTurned ? (box.height, box.width) : (box.width, box.height)
            sizes[PageSize(measuring: w, h), default: 0] += 1
            let all = page.string ?? ""
            printed.append(Self.lines(all))
            indented.append(isTurned ? [] : Self.indented(page, all))
        }
        size = sizes.max { ($0.value, $1.key.height) < ($1.value, $0.key.height) }?.key ?? .letter
        guard printed.contains(where: { $0.joined().contains(where: \.isLetter) }) else { throw Failure.noWords }

        // What a file says is often the name of a draft, or of whoever the computer belongs to. Then the title page knows better.
        let front = Self.titlePage(printed)
        let opening = printed.prefix(4).joined().joined(separator: " ").lowercased()
        func known(_ said: String?, _ seen: String?) -> String? {
            guard let said, seen == nil || opening.contains(said.lowercased()) else { return seen }
            return said
        }
        title = known(said(.titleAttribute).flatMap { Self.isFileName($0) ? nil : $0 }, front.title)
        author = known(said(.authorAttribute), front.author)

        let (bodies, start) = Self.withoutHeads(printed)
        numbersStartAfter = start
        chapters = Self.outlined(pdf)
        if chapters.count < 2 { chapters = Self.announced(bodies) }
        if chapters.count < 2 { chapters = Self.large(pdf, bodies) }
        let names = Set(chapters.map(\.name))
        pages = zip(bodies, indented).map { lines, starts in
            Self.flowing(lines, starts) { names.contains($0) || Self.isHeading($0) }
        }
    }

    private static func lines(_ s: String) -> [String] {
        s.replacingOccurrences(of: "\u{AD}", with: "").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The lines that start a little further in, as the first one of a paragraph does in most books.
    private static func indented(_ page: PDFPage, _ all: String) -> Set<String> {
        let s = all as NSString
        var found: [(text: String, x: CGFloat)] = []
        s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byLines) { raw, range, _, _ in
            guard let raw, let line = lines(raw).first, let gap = raw.firstIndex(where: { !$0.isWhitespace }) else { return }
            let skipped = raw[..<gap].utf16.count
            // characterBounds(at:) is off by one letter more with every line.
            let few = NSRange(location: range.location + skipped, length: min(3, range.length - skipped))
            if let box = page.selection(for: few)?.bounds(for: page), box.width > 0 { found.append((line, box.minX)) }
        }
        // The furthest to the left that several lines start. Where people talk, most of them are set in.
        var starts: [Int: Int] = [:]
        for f in found { starts[Int((f.x / 2).rounded()), default: 0] += 1 }
        guard let left = starts.filter({ $0.value > 2 }).keys.min() else { return [] }
        let edge = CGFloat(left) * 2
        return Set(found.filter { $0.x > edge + 6 && $0.x < edge + 45 }.map(\.text))
    }

    /// Many apps put the name of their own file where the title goes: “Microsoft Word - ferry final 3.docx”.
    private static func isFileName(_ title: String) -> Bool {
        title.hasPrefix("Microsoft Word - ") || title.lowercased() == "untitled"
            || title.wholeMatch(of: #/.*\.(?i:docx?|pages|odt|rtf|txt|indd|scriv|md|html?|pdf|tex|dvi)/#) != nil
    }

    // MARK: What it is called

    /// What stands on one of the first pages that has little on it: a title above “by Ana Reis”, or two lines that are above the pages again.
    private static func titlePage(_ pages: [[String]]) -> (title: String?, author: String?) {
        let early = pages.prefix(4).filter { $0.count < 16 && $0.joined().count < 400 }
        // Others are on that page as well: whoever published it, drew it or put it into English.
        let by =
            #/(?i)(?:(?:(?:an?|uma?)\s+)?(?:novel|novella|memoir|romance|story|stories|poems?|thriller|written|escrito)\s+)?(?:by|por|par|von|di)\b:?\s*(.*)/#
        let kind = #/(?i)(?:(?:an?|the|uma?|o)\s+)?(?:novel|novella|memoir|romance|story|stories|poems?|thriller)/#
        for lines in early {
            for k in lines.indices.dropFirst() {
                guard let m = lines[k].wholeMatch(of: by) else { continue }
                let rest = String(m.1)
                guard let author = name(rest.isEmpty && lines.indices.contains(k + 1) ? lines[k + 1] : rest) else { continue }
                var above = Array(lines[..<k])
                while let l = above.last, l.wholeMatch(of: kind) != nil { above.removeLast() }
                guard let last = above.popLast() else { return (nil, author) }
                // A long one goes over several lines. What is above it on a manuscript is an address.
                let more = above.suffix(2).reversed().prefix { !$0.contains { $0.isNumber || "@:".contains($0) } && name($0) != author }
                return (calm((more.reversed() + [last]).joined(separator: " ")), author)
            }
        }
        var above: [String: Int] = [:]
        for p in pages.dropFirst(4) {
            for l in Set([p.first, p.dropFirst().first].compactMap { $0.map(bare) }) { above[l, default: 0] += 1 }
        }
        for lines in early {
            let back = lines.filter { above[bare($0), default: 0] * 5 > pages.count }
            guard back.count == 2, pages.count > 9 else { continue }
            return name(back[0]) != nil && name(back[1]) == nil ? (calm(back[1]), name(back[0])) : (calm(back[0]), name(back[1]))
        }
        return (nil, nil)
    }

    /// Two to five words that could be what somebody is called, without what is in brackets behind them.
    private static func name(_ line: String) -> String? {
        let s = calm(line.replacing(#/\s*\(.*?\)/#, with: "").trimmingCharacters(in: .whitespaces))
        let words = s.split(separator: " ")
        guard (2...5).contains(words.count), !s.contains(where: { $0.isNumber || "@:;!?,“”\"".contains($0) }),
            words.allSatisfy({ $0.first!.isUppercase || small.contains(String($0)) }),
            // “The Last Ferry” isn’t somebody.
            words[0].first!.isUppercase, !small.contains(words[0].lowercased())
        else { return nil }
        return s
    }
    private static let small: Set<String> = Set(
        "a an and as at but by for from in of on or the to with e o os as um uma de da do das dos y el la los las le les du des und der die das van von"
            .split(separator: " ").map(String.init))

    /// “THE LAST FERRY” the way people write it. Letters that want capitals make them again.
    private static func calm(_ s: String) -> String {
        guard s.count > 3, s == s.uppercased(), s != s.lowercased() else { return s }
        return s.lowercased().split(separator: " ").enumerated().map { $0 > 0 && small.contains(String($1)) ? String($1) : $1.capitalized }
            .joined(separator: " ")
    }

    // MARK: Taking pages apart

    /// A head without the number in it. Empty for a number alone. The number of a chapter is part of its name.
    private static func bare(_ line: String) -> String {
        isHeading(line)
            ? line.lowercased()
            : line.lowercased().filter { !$0.isNumber && !isBroken($0) }.trimmingCharacters(in: CharacterSet(charactersIn: " |/·•–—-.[]()"))
    }

    /// Some PDFs don’t say which letter a shape stands for. Page numbers in fancy figures come out like that.
    private static func isBroken(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { [.control, .privateUse, .unassigned].contains($0.properties.generalCategory) || $0 == "\u{FFFD}" }
    }

    /// Pages without their numbers and running heads, and where the numbers start.
    private static func withoutHeads(_ pages: [[String]]) -> ([[String]], Int?) {
        func isRoman(_ line: String) -> Bool { (1...6).contains(line.count) && line.allSatisfy { "ivxl".contains($0) } }
        func edges(_ p: [String]) -> Set<Int> { Set([0, 1, p.count - 2, p.count - 1].filter(p.indices.contains)) }
        var seen: [String: [Int]] = [:]
        for (i, p) in pages.enumerated() {
            for key in Set(edges(p).map { bare(p[$0]) }) where !key.isEmpty { seen[key, default: []].append(i) }
        }
        var starts: [Int: Int] = [:]
        let out = pages.enumerated().map { i, p in
            let edges = edges(p)
            let isNumbered = edges.contains { bare(p[$0]).isEmpty || isRoman(p[$0]) }
            return p.enumerated().filter { k, line in
                guard edges.contains(k) else { return true }
                let key = bare(line)
                let on = seen[key] ?? []
                // Nobody ends a head with a full stop. Something short that people often say does.
                let isHead = on.count > 2 && !(line.last.map { ".!?…”\"»".contains($0) } ?? false)
                guard key.isEmpty && line.contains(where: { $0.isNumber || isBroken($0) }) || isRoman(line) || isHead else { return true }
                if !isHeading(line), !line.contains(where: isBroken),
                    let n = line.split(whereSeparator: { !$0.isNumber }).compactMap({ Int($0) }).last, n < 10_000
                {
                    starts[i + 1 - n, default: 0] += 1
                }
                // The name of a chapter is above every page of it, and only the first time it is its heading. The name of the book and of whoever
                // wrote it are above all of them, and mean something on the title page, which has no number.
                return isHead && on.first == i && (on.count * 4 < pages.count || !isNumbered)
            }.map(\.element)
        }
        let all = starts.values.reduce(0, +)
        let start = starts.max { ($0.value, $1.key) < ($1.value, $0.key) }.flatMap { $0.value > 2 && $0.value * 5 > all * 3 ? $0.key : nil }
        return (out, start.flatMap { $0 >= 0 ? $0 : nil })
    }

    /// How long a line is that goes all the way across.
    private static func across(_ lines: [String]) -> Int {
        let all = lines.map(\.count).sorted()
        return all.isEmpty ? 0 : all[all.count * 3 / 4]
    }

    /// Printed lines put back together into paragraphs.
    private static func flowing(_ lines: [String], _ starts: Set<String>, _ isHeading: (String) -> Bool) -> String {
        let full = Double(across(lines))
        var out = ""
        var last = ""
        for line in lines {
            defer { last = line }
            guard !out.isEmpty else {
                out = line
                continue
            }
            let isDone = last.last.map { ".!?…:”\"»".contains($0) } ?? false
            if isHeading(last) || isHeading(line) || starts.contains(line) || Double(last.count) < full * (isDone ? 0.86 : 0.5) {
                out += "\n" + line
            } else if last.hasSuffix("-"), line.first?.isLowercase == true {
                out.removeLast()
                out += line
            } else {
                out += " " + line
            }
        }
        return out
    }

    // MARK: Finding the chapters

    /// The way the app the book was written in listed them.
    private static func outlined(_ pdf: PDFDocument) -> [Chapter] {
        func children(_ o: PDFOutline?) -> [PDFOutline] { (0..<(o?.numberOfChildren ?? 0)).compactMap { o?.child(at: $0) } }
        var level = children(pdf.outlineRoot)
        // The whole book under one heading.
        if level.count == 1 { level = children(level[0]) }
        return level.compactMap { o in
            guard let name = o.label?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, let page = o.destination?.page else {
                return nil
            }
            return Chapter(name: name, page: pdf.index(for: page) + 1)
        }
    }

    private static let openers: Set<String> = Set(
        """
        chapter capítulo capitulo chapitre capitolo kapitel hoofdstuk part parte partie teil
        prologue prólogo prologo prolog epilogue epílogo epilogo epilog épilogue interlude interlúdio interludio
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// “Chapter 5”, “CAPÍTULO CINCO: O CAIS” or “Prologue”.
    private static func isHeading(_ line: String) -> Bool {
        // Only lines that begin like one are looked at closely. Doing it with all of them would take longer than reading the book.
        guard let first = line.split(maxSplits: 1, whereSeparator: \.isWhitespace).first, openers.contains(first.lowercased()) else {
            return false
        }
        let numbered =
            // “Chapter Five” is one, “Part of me” isn’t.
            #/(?i:chapter|cap[ií]tulo|chapitre|capitolo|kapitel|hoofdstuk|part|parte|partie|teil)\s+([0-9]{1,3}|[IVXLC]{1,7}|\p{Lu}\p{L}{1,11}([ -]\p{L}{2,12})?)[.:]?(\s*[:–—-]\s*.{1,60})?/#
        let alone = #/(?i)(prologue|pr[óo]logo|prolog|epilogue|ep[ií]logo|epilog|épilogue|interlude|interl[úu]dio)/#
        return line.count < 80 && (line.wholeMatch(of: numbered) != nil || line.wholeMatch(of: alone) != nil)
    }

    /// With the name below them, if they have one.
    private static func announced(_ pages: [[String]]) -> [Chapter] {
        var found: [Chapter] = []
        for (i, lines) in pages.enumerated() {
            // Where there are several on a page, it is a table of contents.
            let here = lines.indices.filter { isHeading(lines[$0]) }
            guard here.count < 3 else { continue }
            for k in here {
                var name = lines[k]
                if lines.indices.contains(k + 1), !name.contains(":"), !here.contains(k + 1) {
                    let next = lines[k + 1]
                    let ends = next.last.map { ".!?…”’\"'»,;".contains($0) } ?? true
                    // Somebody who talks right away isn’t what the chapter is called.
                    let speaks = next.first.map { "“‘„«\"'—–".contains($0) } ?? false
                    if !ends, !speaks, Double(next.count) < Double(across(lines)) * 0.75, lines.count > k + 2 { name += ": " + next }
                }
                guard !found.contains(where: { $0.name.lowercased() == name.lowercased() }) else { continue }
                // A heading that got left behind at the foot of a page belongs to the next one.
                let isLeft = k > 0 && k == lines.count - 1 && i + 1 < pages.count
                found.append(Chapter(name: name, page: isLeft ? i + 2 : i + 1))
            }
        }
        return found
    }

    /// Whatever is set in larger letters where a page starts, on pages that aren't full or come after one that isn't.
    private static func large(_ pdf: PDFDocument, _ pages: [[String]]) -> [Chapter] {
        /// Lines with the size of their letters.
        func set(_ i: Int) -> [(text: String, size: CGFloat, count: Int)] {
            guard let a = pdf.page(at: i)?.attributedString else { return [] }
            var out: [(String, CGFloat, Int)] = []
            a.enumerateAttribute(.font, in: NSRange(location: 0, length: a.length)) { v, r, _ in
                guard let v else { return }
                out.append((a.attributedSubstring(from: r).string, CTFontGetSize(v as! CTFont), r.length))
            }
            return out
        }
        let counts = pages.map(\.count).sorted()
        let full = Double(counts[counts.count * 3 / 4])
        func isShort(_ i: Int) -> Bool { i < 0 || Double(pages[i].count) < full * 0.86 }
        let n = pages.count
        var usual: [CGFloat: Int] = [:]
        for i in Set((1...7).map { $0 * n / 8 }) where i < n { for run in set(i) { usual[run.size, default: 0] += run.count } }
        guard let body = usual.max(by: { $0.value < $1.value })?.key else { return [] }
        var found: [Chapter] = []
        for i in pages.indices where !pages[i].isEmpty && (isShort(i) || isShort(i - 1)) {
            let runs = set(i).filter { !$0.text.allSatisfy(\.isWhitespace) }
            // What is above it could be a page number, or half a head.
            guard let k = runs.prefix(4).firstIndex(where: { $0.size >= body * 1.2 }) else { continue }
            let name = runs[k...].prefix { $0.size >= body * 1.2 }.map(\.text).joined(separator: " ")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // A title page is all large letters, and no chapter.
            guard name.count < 90, runs.contains(where: { $0.size < body * 1.2 && $0.count > 80 }) else { continue }
            found.append(Chapter(name: name, page: i + 1))
        }
        return found
    }
}

extension String {
    fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
