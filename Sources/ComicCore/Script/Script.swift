import Foundation

/// A comic script as plain text, the way comics writers type them:
///
///     PAGE 1
///     PANEL 1: Wide shot. A balloon climbs over the rooftops.
///     CAPTION: Lisbon, 6:40 AM.
///     MIA: We're *actually* doing this!
///     REX (thinking): Don't look down.
///     SFX: FWOOSH
public struct Script: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case balloon(Balloon.Kind)
            case effect
        }
        public var kind: Kind
        public var speaker: String
        public var text: String
        /// The balloon type came from the writer, so it should not be second-guessed.
        public var isExplicit: Bool
        public var offPanel: Bool

        public init(_ kind: Kind, speaker: String = "", text: String, isExplicit: Bool = false, offPanel: Bool = false) {
            self.kind = kind
            self.speaker = speaker
            self.text = text
            self.isExplicit = isExplicit
            self.offPanel = offPanel
        }
    }

    public struct Panel: Equatable, Sendable {
        public var description: String
        public var lines: [Line]
        public init(description: String = "", lines: [Line] = []) {
            self.description = description
            self.lines = lines
        }
    }

    public struct Page: Equatable, Sendable {
        public var panels: [Panel]
        public init(panels: [Panel] = []) { self.panels = panels }
    }

    public var title: String
    public var pages: [Page]

    public init(title: String = "", pages: [Page] = []) {
        self.title = title
        self.pages = pages
    }

    public var speakers: [String] {
        var out: [String] = []
        for l in pages.flatMap(\.panels).flatMap(\.lines) where !l.speaker.isEmpty && !out.contains(l.speaker) { out.append(l.speaker) }
        return out
    }

    public var lineCount: Int { pages.flatMap(\.panels).reduce(0) { $0 + $1.lines.count } }

    // MARK: Reading

    public init(parsing text: String) {
        self.init()
        var inDialogue = false
        // Words before the first page or panel are a title. If neither ever comes, they describe the first panel.
        var opening: [String] = []
        func headed() {
            if title.isEmpty, let first = opening.first { title = first }
            opening = []
        }
        func panel(_ change: (inout Panel) -> Void) {
            if pages.isEmpty { pages.append(Page()) }
            if pages[pages.count - 1].panels.isEmpty { pages[pages.count - 1].panels.append(Panel()) }
            let i = pages.count - 1
            let j = pages[i].panels.count - 1
            change(&pages[i].panels[j])
        }
        func describe() {
            if !opening.isEmpty {
                let words = opening.joined(separator: " ")
                opening = []
                panel { $0.description = words }
            }
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                inDialogue = false
                continue
            }
            if let rest = Self.heading("page", line) {
                headed()
                pages.append(Page())
                inDialogue = false
                if !rest.isEmpty { panel { $0.description = rest } }
            } else if let rest = Self.heading("panel", line) {
                headed()
                if pages.isEmpty { pages.append(Page()) }
                pages[pages.count - 1].panels.append(Panel(description: rest))
                inDialogue = false
            } else if let (name, mode, words) = Self.cue(line) {
                if name.lowercased() == "title" {
                    title = words
                    continue
                }
                describe()
                panel { $0.lines.append(Self.line(name, mode, words)) }
                inDialogue = true
            } else if inDialogue, raw.first?.isWhitespace == true {
                panel { $0.lines[$0.lines.count - 1].text += " " + Self.unquoted(line) }
            } else if pages.isEmpty {
                opening.append(line)
            } else {
                panel { $0.description += ($0.description.isEmpty ? "" : " ") + line }
                inDialogue = false
            }
        }
        describe()
    }

    static func heading(_ word: String, _ line: String) -> String? {
        let lower = line.lowercased()
        guard lower.hasPrefix(word) else { return nil }
        var rest = Substring(line.dropFirst(word.count))
        // "Panel 3", "PANEL THREE:", "Page 1 - splash", but not "Panels of light".
        guard rest.first.map({ !$0.isLetter }) ?? true else { return nil }
        rest = rest.drop { " #.:-–—".contains($0) }
        let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        let first = rest.prefix { $0.isLetter || $0.isNumber }
        guard first.allSatisfy(\.isNumber) || numbers.contains(first.lowercased()) else { return nil }
        rest = rest.dropFirst(first.count).drop { " .:-–—)".contains($0) }
        return String(rest)
    }

    private static let notSpeakers: Set<String> = [
        "wide shot", "wide", "medium shot", "long shot", "close-up", "close up", "closeup", "close", "extreme close-up", "note", "notes",
        "inset",
        "background", "foreground", "int", "ext", "angle", "view", "setting", "scene", "time", "action", "description", "splash", "later",
        "art",
    ]

    static func cue(_ line: String) -> (name: String, mode: String, text: String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        var name = line[..<colon].trimmingCharacters(in: .whitespaces)
        var mode = ""
        let text = unquoted(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        if let open = name.firstIndex(of: "("), name.hasSuffix(")") {
            mode = String(name[name.index(after: open)...].dropLast()).lowercased()
            name = name[..<open].trimmingCharacters(in: .whitespaces)
        }
        guard !name.isEmpty, name.count <= 32, !text.isEmpty, name.contains(where: \.isLetter),
            !name.contains(where: { ".!?\"“,;".contains($0) })
        else { return nil }
        let words = name.split(separator: " ")
        guard !notSpeakers.contains(name.lowercased()) else { return nil }
        let shouted = name == name.uppercased()
        guard (shouted && words.count <= 5) || (words.count == 1 && name.first!.isUppercase) else { return nil }
        return (name, mode, text)
    }

    private static func line(_ name: String, _ mode: String, _ text: String) -> Line {
        switch name.lowercased() {
        case "caption", "cap", "captions", "narration", "narrator", "box": return Line(.balloon(.caption), text: text, isExplicit: true)
        case "sfx", "fx", "sound", "sound effect", "sound fx": return Line(.effect, text: text, isExplicit: true)
        default: break
        }
        func says(_ words: String...) -> Bool { words.contains { mode.contains($0) } }
        let off = says("o.s", "off", "o.p")
        let speaker = name.uppercased()
        let kind: Balloon.Kind? =
            says("think", "thought", "to self", "himself", "herself")
            ? .thought
            : says("whisper", "quiet", "soft", "sotto", "breath", "mutter")
                ? .whisper
                : says("shout", "yell", "scream", "loud", "holler")
                    ? .shout
                    : says("radio", "phone", "tv", "robot", "electr", "computer", "speaker", "intercom", "screen") ? .electric : nil
        return Line(.balloon(kind ?? Tone.guess(text)), speaker: speaker, text: text, isExplicit: kind != nil, offPanel: off)
    }

    /// Without the quotation marks around it, if they go around all of it: “Hello,” she says. “It's me.” needs its own.
    private static func unquoted(_ s: String) -> String {
        guard s.count > 1, let a = s.first, let b = s.last, "\"“".contains(a), "\"”".contains(b) else { return s }
        let inside = s.dropFirst().dropLast()
        return inside.contains { "\"“”".contains($0) } ? s : String(inside)
    }

    // MARK: Writing

    public var text: String {
        var out = title.isEmpty ? "" : "TITLE: \(title)\n\n"
        for (i, page) in pages.enumerated() {
            out += "PAGE \(i + 1)\n\n"
            for (j, panel) in page.panels.enumerated() {
                out += "PANEL \(j + 1)" + (panel.description.isEmpty ? "" : ": \(panel.description)") + "\n"
                for l in panel.lines {
                    switch l.kind {
                    case .effect: out += "SFX: \(l.text)\n"
                    case .balloon(.caption), .balloon(.plain): out += "CAPTION: \(l.text)\n"
                    case .balloon(let k):
                        let mode =
                            switch k {
                            case .thought: "thinking"
                            case .whisper: "whispering"
                            case .shout: "shouting"
                            case .electric: "radio"
                            default: ""
                            }
                        let notes = [mode, l.offPanel ? "off-panel" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
                        out += "\(l.speaker.isEmpty ? "VOICE" : l.speaker)\(notes.isEmpty ? "" : " (\(notes))"): \(l.text)\n"
                    }
                }
                out += "\n"
            }
        }
        return out.trimmingCharacters(in: .newlines) + "\n"
    }
}

/// Guesses how a line is said from the way it is written. Works offline; Jev does better when it is set up.
public enum Tone {
    public static func guess(_ text: String) -> Balloon.Kind {
        let t = text.trimmingCharacters(in: .whitespaces)
        let letters = t.filter(\.isLetter)
        if t.hasPrefix("("), t.hasSuffix(")") { return .whisper }
        if t.hasSuffix("!!") || (letters.count > 3 && letters == letters.uppercased() && letters != letters.lowercased() && t.contains("!"))
        {
            return .shout
        }
        return .speech
    }
}
