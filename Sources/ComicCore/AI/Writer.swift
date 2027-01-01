import Foundation

/// Writes comic scripts from an idea.
public struct Writer: Sendable {
    public struct Brief: Sendable {
        public var idea: String
        public var pages: Int
        public var panels: Int
        public var tone: String
        /// An existing script to rework instead of starting fresh.
        public var draft: String?
        /// Who has to be in it.
        public var cast: [CastMember]
        /// What kind of story it is, in a template's words.
        public var guidance: String
        /// The pictures will be people cut out of their photos in front of simple places, so it has to be a story that can be told that way.
        public var staged: Bool
        /// The words go under the pictures.
        public var storybook: Bool
        public init(
            idea: String, pages: Int = 2, panels: Int = 5, tone: String = "Funny", draft: String? = nil, cast: [CastMember] = [],
            guidance: String = "", staged: Bool = false, storybook: Bool = false
        ) {
            self.idea = idea
            self.pages = pages
            self.panels = panels
            self.tone = tone
            self.draft = draft
            self.cast = cast
            self.guidance = guidance
            self.staged = staged
            self.storybook = storybook
        }

        /// How a storybook differs from a comic, for whoever writes it.
        public static let toldBelow =
            "It is a storybook to read aloud, not a comic. Every page has one picture, and the captions are set under it, where they tell the story. So give every page one to three sentences of caption that go on from the page before. They may say what the picture shows. A balloon is for the odd line that is better said than told."

        /// What the story has to go by, for a model or an agent.
        public var facts: String {
            var out: [String] = []
            if !guidance.isEmpty { out.append("What kind of story it is: \(guidance)") }
            if storybook { out.append(Self.toldBelow) }
            if !cast.isEmpty {
                out.append(
                    "Who is in it. Use exactly these names, and give everybody something to do:\n"
                        + cast.map { m in
                            let about = [m.role, m.look].filter { !$0.isEmpty }.joined(separator: "; ")
                            return "- \(m.name)" + (about.isEmpty ? "" : ": \(about)")
                                + (m.photos.isEmpty
                                    ? "" : " (a real person or animal, drawn from a photo, so don’t make up what they look like)")
                        }.joined(separator: "\n"))
            }
            if staged {
                out.append(
                    "The pictures will be photos of these people, cut out and placed in front of simple drawn places. So start every description with where it is, one of: \(Place.allCases.map { $0.name.lowercased() }.joined(separator: ", ")), and whether it is night. Then say by name who can be seen, and write “Close on” for a close-up. Things and actions can’t be shown, so let the words and the sound effects tell about them."
                )
            }
            return out.joined(separator: "\n\n")
        }
    }

    public var ai: OpenRouter
    public init(_ ai: OpenRouter) { self.ai = ai }

    static let system = """
        You write scripts for short comics. An artist will draw exactly what you describe and a letterer will place your words, so both have to work on paper.

        How to write it:
        - Each panel is one frozen moment. Describe what a camera would see: who is there, what they are doing, where, how close we are. One or two sentences.
        - Vary the distance between panels. Open with a wide shot that shows where we are. Use close-ups for reactions.
        - Let pictures do the telling. Some panels should have no words at all.
        - At most three lines of dialogue in a panel, and at most fifteen words in a line. Shorter is better.
        - Captions give a time, a place or a thought. They never repeat what the picture shows.
        - Put *asterisks* around the one word in a line that is stressed, and only where it helps.
        - Sound effects are single invented words that sound like the thing, such as KRAKK or FWUMP. Use few.
        - End each page on something that makes the reader turn it. End the story with a turn the reader did not expect but should have.
        - Speakers have short names in capitals. The same character always has the same name.
        - Give every character a fixed look: age, build, hair, clothes, colors. The artist will rely on it in every panel.
        - Write in the language the idea is written in.
        """

    static let schema: [String: Any] = {
        func object(_ p: [String: Any]) -> [String: Any] {
            ["type": "object", "properties": p, "required": p.keys.sorted(), "additionalProperties": false]
        }
        func list(_ of: [String: Any]) -> [String: Any] { ["type": "array", "items": of] }
        let text: [String: Any] = ["type": "string"]
        let line = object([
            "kind": ["type": "string", "enum": ["speech", "thought", "whisper", "shout", "radio", "caption", "effect"]],
            "speaker": ["type": "string", "description": "The speaker's name in capitals. Empty for captions and effects."], "text": text,
            "off_panel": ["type": "boolean", "description": "True when the speaker is not visible in this panel."],
        ])
        return object([
            "title": text, "characters": list(object(["name": text, "look": text])),
            "pages": list(object(["panels": list(object(["description": text, "lines": list(line)]))])),
        ])
    }()

    struct Answer: Decodable {
        struct Line: Decodable { var kind: String, speaker: String, text: String, off_panel: Bool }
        struct Panel: Decodable { var description: String, lines: [Line] }
        struct Page: Decodable { var panels: [Panel] }
        struct Person: Decodable { var name: String, look: String }
        var title: String, characters: [Person], pages: [Page]
    }

    public func write(_ b: Brief) async throws -> (script: Script, cast: [CastMember]) {
        var ask =
            "Write a \(b.storybook ? "storybook" : "comic") of \(b.pages) page\(b.pages == 1 ? "" : "s"), with \(b.panels == 1 ? "one panel" : "about \(b.panels) panels") on each page. Tone: \(b.tone.lowercased()).\n\n"
        if !b.facts.isEmpty { ask += b.facts + "\n\n" }
        ask +=
            b.draft.map {
                "Rework this script rather than starting again:\n\n\($0)\n\nWhat to change: \(b.idea.isEmpty ? "make it tighter and funnier." : b.idea)"
            } ?? "The idea: \(b.idea)"
        let data = try await ai.structured(system: Self.system, user: ask, name: "comic_script", schema: Self.schema).data
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), !a.pages.isEmpty else { throw AIFailure.garbled(ai.wire.service) }
        return (Self.script(a), Self.cast(b.cast, met: a.characters.map { CastMember(name: $0.name.uppercased(), look: $0.look) }))
    }

    /// The people who had to be in it, then whoever else turned up. How somebody with a photo looks is not for a writer to say.
    static func cast(_ given: [CastMember], met: [CastMember]) -> [CastMember] {
        given.map { m in
            guard m.look.isEmpty, m.photos.isEmpty, let found = met.first(where: { $0.name == m.name }) else { return m }
            var m = m
            m.look = found.look
            return m
        } + met.filter { n in !given.contains { $0.name == n.name } }
    }

    static func script(_ a: Answer) -> Script {
        Script(
            title: a.title,
            pages: a.pages.map { page in
                Script.Page(
                    panels: page.panels.map { p in
                        Script.Panel(
                            description: p.description.replacingOccurrences(of: "\n", with: " "),
                            lines: p.lines.compactMap { l in
                                let text = l.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                                guard !text.isEmpty else { return nil }
                                if l.kind == "effect" { return Script.Line(.effect, text: text, isExplicit: true) }
                                let kind: Balloon.Kind =
                                    ["thought": .thought, "whisper": .whisper, "shout": .shout, "radio": .electric, "caption": .caption][
                                        l.kind] ?? .speech
                                return Script.Line(
                                    .balloon(kind),
                                    speaker: kind == .caption ? "" : l.speaker.uppercased().replacingOccurrences(of: ":", with: ""),
                                    text: text, isExplicit: true, offPanel: l.off_panel)
                            })
                    })
            })
    }
}
