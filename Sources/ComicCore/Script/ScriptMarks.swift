import Foundation

/// What each stretch of a script means, read the same way `Script` reads it, for editors that show it.
public struct ScriptMark: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case title, page, panel, description, speaker, caption, effect, stress }
    public var kind: Kind
    public var range: NSRange
}

extension Script {
    public static func marks(in text: String) -> [ScriptMark] {
        var out: [ScriptMark] = []
        var opening: ScriptMark?
        var begun = false
        let all = text as NSString
        all.enumerateSubstrings(in: NSRange(location: 0, length: all.length), options: .byLines) { raw, whole, _, _ in
            guard let raw else { return }
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return }
            let start = whole.location + (raw as NSString).range(of: line).location
            func mark(_ kind: ScriptMark.Kind, _ from: Int = 0, _ length: Int) {
                out.append(ScriptMark(kind: kind, range: NSRange(location: start + from, length: length)))
            }
            let length = line.utf16.count
            for (word, kind) in [("page", ScriptMark.Kind.page), ("panel", .panel)] {
                guard let rest = heading(word, line) else { continue }
                if !begun, let opening { out.insert(opening, at: 0) }
                begun = true
                mark(kind, 0, length - rest.utf16.count)
                if !rest.isEmpty { mark(.description, length - rest.utf16.count, rest.utf16.count) }
                return
            }
            if let (name, _, _) = cue(line), let colon = line.firstIndex(of: ":") {
                let head = line[...colon].utf16.count
                switch name.lowercased() {
                case "title": mark(.title, 0, length)
                case "caption", "cap", "captions", "narration", "narrator", "box":
                    mark(.caption, 0, head)
                    begun = true
                case "sfx", "fx", "sound", "sound effect", "sound fx":
                    mark(.effect, 0, head)
                    begun = true
                default:
                    mark(.speaker, 0, head)
                    begun = true
                }
                // *Stressed* words.
                var at = line.startIndex
                while let a = line[at...].firstIndex(of: "*"), let b = line[line.index(after: a)...].firstIndex(of: "*") {
                    let from = line[..<a].utf16.count
                    mark(.stress, from, line[a...b].utf16.count)
                    at = line.index(after: b)
                }
            } else if !begun, opening == nil {
                opening = ScriptMark(kind: .title, range: NSRange(location: start, length: length))
            } else if begun, raw.first?.isWhitespace != true {
                mark(.description, 0, length)
            }
        }
        return out
    }
}
