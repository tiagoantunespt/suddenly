import AppKit
import CoreText
import Foundation

/// Finds files that ship with the app, whether it runs from a .app bundle, `swift run` or the tests.
public enum Bundled {
    /// The app this program belongs to, also for the helper inside it, which `Bundle.main` takes for a program of its own.
    public static let app: Bundle? = {
        if Bundle.main.bundleURL.pathExtension == "app" { return Bundle.main }
        let here = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        let around = sequence(first: here) { $0.path == "/" ? nil : $0.deletingLastPathComponent() }.first { $0.pathExtension == "app" }
            .flatMap(Bundle.init)
        // Tests run inside Xcode, which is an app too.
        return around?.url(forResource: "Suddenly_ComicCore", withExtension: "bundle") == nil ? nil : around
    }()

    public static func url(_ path: String) -> URL? {
        let roots = [
            app?.resourceURL?.appendingPathComponent("Suddenly_ComicCore.bundle"), Bundle.main.resourceURL,
            Bundle.main.resourceURL?.appendingPathComponent("Suddenly_ComicCore.bundle"),
            Bundle.main.bundleURL.appendingPathComponent("Suddenly_ComicCore.bundle"),
        ]
        for root in roots.compactMap({ $0 }) {
            for candidate in [root.appendingPathComponent(path), root.appendingPathComponent("Contents/Resources/\(path)")]
            where FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        guard app == nil else { return nil }
        let candidate = Bundle.module.bundleURL.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : Bundle.module.url(forResource: path, withExtension: nil)
    }
}

public enum LetteringFonts {
    public static let defaultFamily = "Suddenly Letters"
    public static let effectFamily = "Suddenly Boom"

    /// Loads the bundled fonts for this process. Safe to call more than once.
    public static func register() { _ = once }

    private static let once: Void = {
        guard let folder = Bundled.url("Fonts"),
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return }
        for f in files where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
    }()

    public static let families: [String] = installed([
        defaultFamily, "Chalkboard SE", "Comic Sans MS", "Marker Felt", "Noteworthy", "Bradley Hand", "American Typewriter", "Futura",
        "Helvetica Neue",
    ])
    public static let effectFamilies: [String] = installed([
        effectFamily, defaultFamily, "Impact", "Phosphate", "Marker Felt", "Futura", "Chalkduster", "American Typewriter", "Didot",
        "Zapfino",
    ])

    /// For the words of a storybook, in capitals and small letters.
    public static let bookFamilies: [String] = installed([
        "Baskerville", "Georgia", "Palatino", "Hoefler Text", "Iowan Old Style", "Gill Sans", "Avenir Next", "Futura", "Chalkboard SE",
        "American Typewriter", defaultFamily,
    ])

    /// For titles that are set like a book's.
    public static let titleFamilies: [String] = installed([
        "Baskerville", "Didot", "Futura", "Avenir Next", "American Typewriter", "SignPainter", "Chalkboard SE", "Bodoni 72", "Big Caslon",
        "Georgia", "Hoefler Text", "Gill Sans", "Optima", "Rockwell", "DIN Condensed", effectFamily, defaultFamily,
    ])

    /// A font of this Mac by the name somebody calls it. nil when it has none like that.
    public static func family(_ name: String) -> String? {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        return ([defaultFamily, effectFamily] + NSFontManager.shared.availableFontFamilies).first {
            $0.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    private static func installed(_ names: [String]) -> [String] {
        register()
        return names.filter { NSFontManager.shared.availableMembers(ofFontFamily: $0) != nil || $0.hasPrefix("Suddenly") }
    }

    /// Our own font has two drawings of every letter, so text set in it can alternate between them.
    public static func hasAlternates(_ family: String) -> Bool { family == defaultFamily || family == effectFamily }

    public static func font(_ family: String, size: CGFloat, bold: Bool = false, italic: Bool = false) -> CTFont {
        register()
        if family == effectFamily { return CTFontCreateWithName("SuddenlyBoom" as CFString, size, nil) }
        if family == defaultFamily {
            let style = bold && italic ? "BoldItalic" : bold ? "Bold" : italic ? "Italic" : "Regular"
            return CTFontCreateWithName("SuddenlyLetters-\(style)" as CFString, size, nil)
        }
        var traits: NSFontTraitMask = []
        if bold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }
        let weight = bold ? 9 : 5
        if let f = NSFontManager.shared.font(withFamily: family, traits: traits, weight: weight, size: size)
            ?? NSFontManager.shared.font(withFamily: family, traits: [], weight: weight, size: size)
        {
            return f as CTFont
        }
        return CTFontCreateWithName("SuddenlyLetters-Regular" as CFString, size, nil)
    }
}

/// The conventions of comic lettering.
public enum LetteringRules {
    /// Capitals, with letters alternating between the font's two drawings, and the crossed I
    /// kept for the word "I" and its contractions, as letterers do.
    public static func capitals(_ text: String, alternates: Bool) -> String {
        let upper = text.uppercased()
        guard alternates else { return upper }
        var out = ""
        var word = ""
        var recent: [Character: Int] = [:]
        var position = 0
        func flush() {
            guard !word.isEmpty else { return }
            let bare = word.trimmingCharacters(in: CharacterSet.letters.inverted)
            let isPronoun = bare == "I" || bare.hasPrefix("I'") || bare.hasPrefix("I’") || bare.hasPrefix("I-")
            for (i, c) in word.enumerated() {
                position += 1
                if c == "I" {
                    let first = word.prefix(i).allSatisfy { !$0.isLetter }
                    out.append(isPronoun && first ? "I" : "i")
                } else if c.isLetter {
                    // The same letter close by gets the other drawing.
                    let useSmall = (recent[c].map { position - abs($0) < 9 && $0 > 0 }) ?? false
                    recent[c] = useSmall ? -position : position
                    out += useSmall ? c.lowercased() : String(c)
                } else {
                    out.append(c)
                }
            }
            word = ""
        }
        for c in upper {
            if c.isWhitespace {
                flush()
                out.append(c)
                position += 1
            } else {
                word.append(c)
            }
        }
        flush()
        return out
    }

    /// Splits `text` into plain and *stressed* runs.
    public static func runs(_ text: String) -> [(text: String, stressed: Bool)] {
        var out: [(String, Bool)] = []
        var current = ""
        var stressed = false
        scan(text) { c, _, isMark in
            if isMark {
                if !current.isEmpty { out.append((current, stressed)) }
                current = ""
                stressed.toggle()
            } else {
                current.append(c)
            }
        }
        if !current.isEmpty { out.append((current, stressed)) }
        return out
    }

    /// For each character that is drawn, where it sits in `text` (UTF-16).
    static func positions(_ text: String) -> [Int] {
        var out: [Int] = []
        scan(text) { c, at, isMark in if !isMark { for k in 0..<c.utf16.count { out.append(at + k) } } }
        return out
    }

    /// Walks through `text`, telling stars that mark stress from stars that are just stars.
    private static func scan(_ text: String, _ body: (Character, Int, Bool) -> Void) {
        let chars = Array(text)
        var stressed = false
        var at = 0
        for (i, c) in chars.enumerated() {
            let isMark =
                c == "*" && (stressed || (i + 1 < chars.count && !chars[i + 1].isWhitespace && chars[(i + 1)...].dropFirst().contains("*")))
            if isMark { stressed.toggle() }
            body(c, at, isMark)
            at += c.utf16.count
        }
    }
}
