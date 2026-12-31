import CoreGraphics
import Foundation

/// A kind of story to start from: who is in it, what it asks about, how it should feel,
/// and a finished script that only needs names. Whoever writes the real one, a model or an agent, gets the same advice.
public struct StoryTemplate: Identifiable, Equatable, Sendable {
    public struct Role: Equatable, Sendable {
        /// Who they are in the story.
        public var role: String
        /// What the script calls them until somebody says otherwise.
        public var name: String
        /// Who plays them until there is a photo.
        public var player: Player
    }

    /// Something the story asks about.
    public struct Blank: Identifiable, Equatable, Sendable {
        public var id: String, ask: String, example: String
        /// What it is when nobody says. Without it, the lines that need it are left out.
        public var otherwise: String?
    }

    public var id: String, name: String, line: String
    public var cover: Cover
    public var tone: String, style: Illustrator.Style, size: PageSize, pages: Int
    public var roles: [Role]
    /// How many of them it can't do without.
    public var fewest: Int
    public var blanks: [Blank]
    /// Things that could happen, with {1}, {2} and {3} for the people in it.
    public var ideas: [String]
    /// For whoever writes it.
    public var guidance: String
    public var usual: Staging.Setting
    var ready: String

    public static func == (a: StoryTemplate, b: StoryTemplate) -> Bool { a.id == b.id }
    public static func named(_ id: String) -> StoryTemplate? { all.first { $0.id == id } }

    // MARK: Filling it in

    /// The people it comes with.
    public var cast: [CastMember] { roles.map { CastMember(name: $0.name, role: $0.role, player: $0.player) } }

    /// Who plays which part of the finished script: whoever was meant to, or else somebody like them. An empty name is a part nobody plays.
    public func parts(for cast: [CastMember]) -> [String] {
        var left = cast
        var out = roles.map { r in left.firstIndex { $0.role == r.role }.map { left.remove(at: $0).name } ?? "" }
        for i in roles.indices where out[i].isEmpty {
            if let k = left.firstIndex(where: { ($0.build == .pet) == (roles[i].player.build == .pet) }) {
                out[i] = left.remove(at: k).name
            }
        }
        // What the story can't do without, somebody has to play, even if it's the dog. And it is always about somebody, when there is anybody.
        let needed = max(1, fewest)
        for i in out.indices.prefix(needed) where out[i].isEmpty {
            if !left.isEmpty {
                out[i] = left.removeFirst().name
            } else if let k = out.indices.dropFirst(needed).first(where: { !out[$0].isEmpty }) {
                out[i] = out[k]
                out[k] = ""
            }
        }
        return out
    }

    /// The finished script, about these people. Lines about somebody who isn't there, or about something nobody has said, are left out.
    public func script(_ names: [String], _ answers: [String: String] = [:]) -> Script {
        Script(parsing: Self.fill(ready, names, settled(answers)))
    }

    /// Ideas that work with the people there are.
    public func ideas(_ names: [String]) -> [String] { ideas.compactMap { Self.fill($0, names, [:]) }.filter { !$0.isEmpty } }

    /// What somebody has filled in, in words, for whoever writes the story.
    public func told(_ answers: [String: String]) -> String {
        blanks.compactMap { b in
            let a = (answers[b.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return a.isEmpty ? nil : "\(b.ask) \(a)"
        }.joined(separator: "\n")
    }

    private func settled(_ answers: [String: String]) -> [String: String] {
        let given = answers.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.value.isEmpty }
        // With nothing at all to go by, a lesson teaches its example.
        if given.isEmpty, !blanks.isEmpty, blanks.allSatisfy({ $0.otherwise == nil }), blanks.count > 1 {
            return Dictionary(uniqueKeysWithValues: blanks.map { ($0.id, $0.example) })
        }
        return blanks.reduce(into: given) { if $0[$1.id] == nil { $0[$1.id] = $1.otherwise } }
    }

    /// {1} is the first of the people and {topic} an answer. A part in [brackets], a line or a whole panel goes when something in it is missing;
    /// what comes after it with a | in front takes its place.
    static func fill(_ text: String, _ names: [String], _ answers: [String: String]) -> String {
        func value(_ key: Substring) -> String? {
            if let n = Int(key) { return names.indices.contains(n - 1) && !names[n - 1].isEmpty ? names[n - 1] : nil }
            return answers[String(key)]
        }
        /// nil when something is missing.
        func put(_ s: String, capitals: Bool, title: Bool = false) -> String? {
            var out = ""
            var rest = Substring(s)
            while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
                let key = rest[rest.index(after: open)..<close]
                guard var v = value(key) else { return nil }
                out += rest[..<open]
                rest = rest[rest.index(after: close)...]
                if Int(key) != nil {
                    v = capitals ? v.uppercased() : v.asName
                } else if title, !(out + rest).allSatisfy(\.isWhitespace) {
                    v = Self.titled(v)
                } else if out.isEmpty || out.hasSuffix(". ") {
                    v = v.prefix(1).uppercased() + v.dropFirst()
                }
                out += v
            }
            return out + rest
        }
        func line(_ s: String) -> String? {
            var s = s
            let heading = s.hasPrefix("PANEL") || s.hasPrefix("PAGE")
            while let open = s.firstIndex(of: "["), let close = s[open...].firstIndex(of: "]") {
                s.replaceSubrange(
                    open...close,
                    with: put(String(s[s.index(after: open)..<close]), capitals: heading) == nil
                        ? "" : String(s[s.index(after: open)..<close]))
            }
            guard !heading, let colon = s.range(of: ": ") else { return put(s, capitals: heading) }
            guard let who = put(String(s[..<colon.upperBound]), capitals: true),
                let words = put(String(s[colon.upperBound...]), capitals: false, title: s.hasPrefix("TITLE"))
            else { return nil }
            return who + words
        }
        var out: [String] = []
        var missing = false
        var skipping = false
        for raw in text.components(separatedBy: "\n") {
            let instead = raw.hasPrefix("|")
            let s = instead ? raw.dropFirst().trimmingCharacters(in: .whitespaces) : raw
            if instead {
                if !missing { continue }
            } else {
                if skipping, !s.hasPrefix("PANEL"), !s.hasPrefix("PAGE") { continue }
                skipping = false
                missing = false
            }
            if let done = line(s) {
                out.append(done)
            } else if !instead {
                missing = true
                skipping = s.hasPrefix("PANEL")
            }
        }
        return out.joined(separator: "\n")
    }
}

extension StoryTemplate {
    /// the edge of the map: the Edge of the Map
    static func titled(_ s: String) -> String {
        let small: Set<String> = ["the", "a", "an", "of", "to", "in", "on", "at", "and", "or", "for", "with", "from", "by"]
        return s.split(separator: " ", omittingEmptySubsequences: false).map {
            small.contains($0.lowercased()) ? String($0) : $0.prefix(1).uppercased() + $0.dropFirst()
        }.joined(separator: " ")
    }
}

extension Writer {
    /// How a story can feel.
    public static let tones = ["Funny", "Tender", "Dramatic", "Mysterious", "Spooky", "For small children"]
}

// MARK: The stories

extension StoryTemplate {
    public static let all: [StoryTemplate] = [family, bedtime, lesson, birthday, pet, trip, hero, gag, idea]

    public static let family = StoryTemplate(
        id: "family", name: "Family story", line: "An ordinary day, until it isn’t.", cover: .family, tone: "Funny", style: .clear,
        size: .comicBook, pages: 2,
        roles: [
            .init(role: "the dad", name: "DAD", player: .man), .init(role: "the daughter", name: "MIA", player: .girl),
            .init(role: "the dog", name: "BISCUIT", player: .dog),
        ], fewest: 2, blanks: [],
        ideas: [
            "{1} fixes the washing machine without reading the manual.", "The power goes out, and nobody remembers how to be bored.",
            "{3} really did eat the homework this time.", "{2} cooks dinner for everybody. Nobody dares to ask what it is.",
        ],
        guidance:
            "A small family moment that goes wrong and ends warmly. Give everybody one clear way of being. Tease gently, and never make a child the butt of the joke.",
        usual: .init(.home),
        ready: """
            TITLE: The Pancake Incident

            PAGE 1
            PANEL 1: The kitchen, in the morning. {1} and {2} stand by the stove.
            {1}: Today I’m making pancakes.
            {2}: Have you done it before?
            PANEL 2: Close on {1}, smiling.
            {1}: I’ve watched a *video*.
            PANEL 3: {1} and {2} jump back from the stove.
            {1} (shouting): AND... FLIP!
            SFX: FWOOSH
            PANEL 4: {2} stares up at the ceiling.
            {2}: It’s stuck to the ceiling.
            {1} (off-panel): Give it a minute.
            PANEL 5: {3} waits right under it, happy.
            {3} (thinking): Best day of my life.
            | PANEL 5: {2} holds out a plate.
            | {2}: I’ll wait here, then.

            PAGE 2
            PANEL 1: Later, in the kitchen. Everybody stares at the ceiling.
            CAPTION: One hour later.
            {2}: Still there.
            {1}: It’s a very *good* pancake.
            PANEL 2: Close on {2}.
            {2}: Can we have cereal?
            PANEL 3: {1} looks up, surprised.
            SFX: SPLAT
            {1}: Found it.
            PANEL 4: On the sofa, at home. Everybody laughs.
            CAPTION: Best breakfast ever.
            {1}: Tomorrow: *waffles*.
            {2} (shouting): NO!
            """)

    public static let bedtime = StoryTemplate(
        id: "bedtime", name: "Bedtime story", line: "Quiet, a little magic, and asleep by the end.", cover: .bedtime, tone: "Tender",
        style: .storybook, size: .comicBook, pages: 2,
        roles: [
            .init(role: "the child who can’t sleep", name: "MIA", player: .girl),
            .init(role: "the cat who comes along", name: "PEPPER", player: .cat),
        ], fewest: 1,
        blanks: [.init(id: "where", ask: "Where do they go?", example: "the moon", otherwise: "the moon")],
        ideas: [
            "{1} finds out where the moon goes in the daytime.", "All the toys are asleep except one, and it needs {1}’s help.",
            "{1} and {2} look for a dream somebody has lost.", "A small cloud follows {1} home and wants to stay the night.",
        ],
        guidance:
            "A bedtime story to read aloud to a small child. Slow, warm and a little magical. Tell most of it in captions, in short plain sentences with a rhythm, and keep balloons few. Nothing frightening, nobody shouts, no loud sound effects. Every page is calmer than the one before, and the last panel has the child asleep in bed.",
        usual: .init(.bedroom, night: true),
        ready: """
            TITLE: {1} Goes to {where}

            PAGE 1
            PANEL 1: The bedroom, at night. {1} sits up in bed.
            CAPTION: Everybody in the house was sleeping. Almost everybody.
            {1}: I’m not tired.
            PANEL 2: Close on {2}.
            {2} (whispering): Neither am I.
            | PANEL 2: The bedroom window, at night. The moon looks in.
            | CAPTION: The moon had heard that one before.
            PANEL 3: {1}[ and {2}] on the rooftops, at night.
            CAPTION: So they tiptoed over the rooftops, past the chimneys and the sleeping birds.
            PANEL 4: Far away, a light in the night sky.
            CAPTION: It was further than it looked. Things at night often are.

            PAGE 2
            PANEL 1: Wide shot, at night. {1}[ and {2}] at {where}.
            CAPTION: And there it was. {where}.
            PANEL 2: Close on {1}, amazed.
            {1} (whispering): It’s so *quiet* here.
            PANEL 3: {2} yawns.
            {2} (whispering): Shh. Even the stars are sleeping.
            | PANEL 3: Nothing but stars, at night.
            | CAPTION: Even the stars were sleeping.
            PANEL 4: The bedroom, at night. {1} is asleep[, with {2} next to the pillow].
            CAPTION: Nobody knows how they got home.
            CAPTION: Good night, {1}.
            """)

    public static let lesson = StoryTemplate(
        id: "lesson", name: "A lesson", line: "Explain something so that it sticks.", cover: .lesson, tone: "Funny", style: .clear,
        size: .comicBook, pages: 1,
        roles: [
            .init(role: "the teacher", name: "MS PARK", player: .woman), .init(role: "a student", name: "LEO", player: .boy),
            .init(role: "a student", name: "ZOE", player: .girl),
        ], fewest: 2,
        blanks: [
            .init(id: "topic", ask: "What is it about?", example: "Why the sky is blue"),
            .init(id: "first", ask: "The first thing to know:", example: "Sunlight is every color mixed together."),
            .init(id: "second", ask: "Then:", example: "Air scatters blue light much more than red."),
            .init(id: "third", ask: "And then:", example: "So blue comes at you from the whole sky."),
            .init(id: "recap", ask: "What should they remember?", example: "Blue light gets scattered the most."),
        ],
        ideas: [
            "How a volcano works, for ten-year-olds.", "Why brackets go first in math.", "What happens to a letter after you post it.",
            "How to cross the street, told by {1}.",
        ],
        guidance:
            "A comic that teaches one thing. Explain it one step to a panel, in plain words the students’ age would use. The student asks what a real student would ask, and gets something slightly wrong once so it can be put right. Use the facts given, and add none you aren’t sure of. The last panel sums it up in one sentence.",
        usual: .init(.classroom),
        ready: """
            TITLE: {topic}

            PAGE 1
            PANEL 1: The classroom. {1} stands at the board, next to {2}.
            {1}: Today: *{topic}*.
            {2}: Is this going to be on the test?
            PANEL 2: Close on {1}.
            {1}: {first}
            | {1}: The first thing to know goes here.
            PANEL 3: {2} is thinking hard.
            {1} (off-panel): {second}
            | {1} (off-panel): What comes next goes here.
            {2} (thinking): So far, so good.
            PANEL 4: {3} is surprised.
            {3}: Wait. So what does that do?
            | PANEL 4: {2} is surprised.
            | {2}: Wait. So what does that do?
            PANEL 5: {1} smiles at the board.
            {1}: {third}
            | {1}: And this is where it all comes together.
            PANEL 6: {2}[ and {3}] cheering in the classroom.
            {2}: Now I *get* it!
            CAPTION: Remember: {recap}
            """)

    public static let birthday = StoryTemplate(
        id: "birthday", name: "Birthday", line: "A present they can read, with them in it.", cover: .birthday, tone: "Funny", style: .retro,
        size: .comicBook, pages: 2,
        roles: [
            .init(role: "the birthday person", name: "ANNA", player: .woman), .init(role: "the son", name: "LEO", player: .boy),
            .init(role: "the dog", name: "BISCUIT", player: .dog),
        ], fewest: 2,
        blanks: [.init(id: "age", ask: "How old are they turning?", example: "40", otherwise: nil)],
        ideas: [
            "{1} tries to blow out the candles. They keep coming back.",
            "Everybody has a different plan for {1}’s birthday, and all of them start at noon.",
            "{1} gets the one present nobody thought to wrap.", "The cake goes missing. {3} looks very calm about it.",
        ],
        guidance:
            "A birthday present in the form of a comic, for the birthday person to read. They are the star. It builds up to something nice on the last page. Say their name, be generous, and make no jokes about getting old unless the idea asks for them.",
        usual: .init(.home),
        ready: """
            TITLE: Happy Birthday, {1}

            PAGE 1
            PANEL 1: At home, in the morning. {1} stands alone.
            {1} (thinking): Nobody has said a *word* about today.
            PANEL 2: {1} and {2} at home.
            {1}: Do you know what day it is?
            {2}: Tuesday?
            PANEL 3: The street. {1} walks alone, sad.
            {1} (thinking): Fine. I’ll buy my own cake.
            PANEL 4: At home, in the dark. Close on {1}.
            {1}: Why is it so dark in here?
            SFX: CLICK

            PAGE 2
            PANEL 1: A party. Everybody cheers.
            {2} (shouting): SURPRISE!
            CAPTION: {age} today!
            PANEL 2: Close on {1}, amazed.
            {1}: You *remembered*!
            PANEL 3: The party. {1} laughs with {2}[ and {3}].
            {2}: We’ve been practicing since *March*.
            {3} (thinking): I’m sorry about the cake.
            CAPTION: Happy birthday, {1}!
            """)

    public static let pet = StoryTemplate(
        id: "pet", name: "The pet’s day", line: "What really happens when you’re out.", cover: .pet, tone: "Funny", style: .cartoon,
        size: .comicBook, pages: 1,
        roles: [.init(role: "the dog", name: "BISCUIT", player: .dog), .init(role: "their human", name: "ANNA", player: .woman)], fewest: 1,
        blanks: [],
        ideas: [
            "{1} trains a new human.", "{1} is sure the vacuum cleaner is planning something.", "Nobody walks {1} today, so {1} walks {2}.",
            "{1} keeps a diary. Every entry is about food.",
        ],
        guidance:
            "The day as the animal sees it. It takes its work very seriously. It never speaks out loud: it thinks, in thought balloons and in captions that sound like a report. People speak as usual, and notice nothing.",
        usual: .init(.home),
        ready: """
            TITLE: What {1} Does All Day

            PAGE 1
            PANEL 1: At home, in the morning. {2} says goodbye to {1}.
            {2}: Be good. I’ll be back soon!
            | PANEL 1: At home, in the morning. {1} hears the front door close.
            | SFX: CLICK
            PANEL 2: Close on {1}.
            {1} (thinking): *Finally*.
            PANEL 3: {1} on the sofa, at home.
            CAPTION: 9:00. Guard the sofa.
            PANEL 4: The kitchen. {1} looks surprised.
            CAPTION: 12:00. Inspect the kitchen.
            SFX: CRASH
            {1} (thinking): It was like that when I got here.
            PANEL 5: At home. {1} is asleep.
            CAPTION: 3:00. Important meeting.
            {1}: Zzz...
            PANEL 6: At home. {2} hugs {1}.
            {2}: Did you miss me?
            {1} (thinking): I was *very* busy.
            | PANEL 6: At home. {1} stands by the door.
            | SFX: CLICK
            | {1} (thinking): Quick. Look normal.
            """)

    public static let trip = StoryTemplate(
        id: "trip", name: "The trip", line: "The way there, wrong turns included.", cover: .trip, tone: "Funny", style: .clear,
        size: .comicBook, pages: 2,
        roles: [
            .init(role: "the mum, who drives", name: "MUM", player: .woman), .init(role: "the son", name: "LEO", player: .boy),
            .init(role: "the grandpa", name: "GRANDPA", player: .grandpa),
        ], fewest: 2,
        blanks: [.init(id: "where", ask: "Where to?", example: "the beach", otherwise: "the beach")],
        ideas: [
            "{1} says there is no need for a map. There is.", "The suitcase that arrives isn’t theirs, and it is much better packed.",
            "{2} counts every cow between home and there.", "It rains all week. It is the best trip they ever have.",
        ],
        guidance:
            "A journey with a goal and something in the way. The places are part of the fun, so go somewhere new every few panels. The real story is how these people get along.",
        usual: .init(.road),
        ready: """
            TITLE: The Road to {where}

            PAGE 1
            PANEL 1: The road, in the morning. {1} stands by the car with {2}[ and {3}].
            {1}: To {where}!
            {2}: Do you know the way?
            PANEL 2: Close on {1}.
            {1}: I have a very good feeling about *left*.
            PANEL 3: The forest. {1} and {2} look around.
            CAPTION: Three hours later.
            {2}: We’ve seen that tree before.
            {1}: That’s a different tree. They’re *related*.
            PANEL 4: The forest, at night. {1} and {2} walk on.
            {2}: Are we lost?
            {1}: We’re *exploring*.

            PAGE 2
            PANEL 1: In the morning. They have come to {where}. Everybody cheers.
            CAPTION: {where}, at last.
            {2} (shouting): WE MADE IT!
            PANEL 2: Close on {3}.
            {3}: I said right. Nobody listens to {3}.
            | PANEL 2: Close on {2}.
            | {2}: Can we stay *forever*?
            PANEL 3: {1} looks back, puzzled.
            {1} (thinking): Now, where did I park?
            """)

    public static let hero = StoryTemplate(
        id: "hero", name: "Superhero", line: "Everybody has a power. Some are small.", cover: .hero, tone: "Dramatic", style: .heroic,
        size: .comicBook, pages: 2,
        roles: [.init(role: "the hero", name: "NOVA", player: .hero), .init(role: "somebody in trouble", name: "LEO", player: .boy)],
        fewest: 1,
        blanks: [.init(id: "power", ask: "What is their power?", example: "finding lost things", otherwise: "finding lost things")],
        ideas: [
            "{1} can fly, but only a hand’s width off the ground.", "The villain is stuck in traffic and asks {1} to wait.",
            "{1} saves the day before breakfast and nobody believes it.",
            "{2} finds out who {1} really is, and has notes about the costume.",
        ],
        guidance:
            "Told as big as a superhero comic, about something small. Heroic captions, dramatic angles, strong sound effects. The power matters in the end, in a way nobody expected.",
        usual: .init(.rooftops, night: true),
        ready: """
            TITLE: The Amazing {1}

            PAGE 1
            PANEL 1: Wide shot. {1} on the rooftops, at night.
            CAPTION: The city sleeps. Somebody doesn’t.
            PANEL 2: Close on {1}.
            CAPTION: {1} has one power: *{power}*.
            {1}: Somebody needs me. I can *feel* it.
            PANEL 3: The street, at night. {2} is scared.
            {2} (shouting): HELP! MY KEYS ARE GONE!
            | PANEL 3: The street, at night, far below.
            | VOICE (shouting, off-panel): HELP! MY KEYS ARE GONE!
            PANEL 4: {1} jumps from the rooftops.
            {1} (shouting): NOT ON MY WATCH!
            SFX: WHOOSH

            PAGE 2
            PANEL 1: The street, at night. {1} stands under a streetlight[, face to face with {2}].
            {1}: Stand back. I’ve trained for this.
            {2}: Please hurry. It’s cold.
            PANEL 2: Close on {1}.
            {1}: They’re in your *hand*.
            PANEL 3: Close on {2}, surprised.
            {2}: ...Thank you, {1}.
            CAPTION: No job too small.
            | PANEL 3: Wide shot. {1} on the rooftops, at night.
            | CAPTION: No job too small.
            """)

    public static let gag = StoryTemplate(
        id: "gag", name: "Gag strip", line: "Three panels and a punch line.", cover: .gag, tone: "Funny", style: .cartoon, size: .strip,
        pages: 1,
        roles: [.init(role: "the dad", name: "DAD", player: .man), .init(role: "the daughter", name: "MIA", player: .girl)], fewest: 1,
        blanks: [],
        ideas: [
            "{1} says it will only take five minutes.", "{2} explains the phone to {1}. Again.",
            "{1} is on a diet. The fridge has opinions.", "{1} and {2} agree about everything, except what they agreed on.",
        ],
        guidance:
            "A newspaper strip: one page of three or four panels in a row. Set it up, let it breathe, land it in the last panel. Very few words. The last line is the funniest, and nothing comes after it.",
        usual: .init(.home),
        ready: """
            TITLE: Five Minutes

            PAGE 1
            PANEL 1: At home, on the sofa. {1} yawns.
            {1}: I’ll just close my eyes for five minutes.
            PANEL 2: {1} is asleep.
            {1}: Zzz...
            PANEL 3: At home. {1} and {2} look at each other.
            {1}: Did I miss anything?
            {2}: *Thursday*.
            | PANEL 3: At home, in the morning. {1} is startled.
            | {1}: Why is it *Thursday*?
            """)

    public static let idea = StoryTemplate(
        id: "idea", name: "My own idea", line: "A blank page and whoever you like.", cover: .idea, tone: "Funny", style: .clear,
        size: .comicBook, pages: 1,
        roles: [.init(role: "who it is about", name: "MIA", player: .girl), .init(role: "a friend", name: "BOLT", player: .robot)],
        fewest: 0, blanks: [],
        ideas: [
            "A bored cat finds out who turns the lighthouse on every night.",
            "The last bus of the night goes somewhere that isn’t on the map.",
            "{1} finds a door in the kitchen that wasn’t there yesterday.", "{2} learns to say sorry, one button at a time.",
        ],
        guidance: "", usual: .init(.home),
        ready: """
            PAGE 1
            PANEL 1: At home, in the morning. {1} stands there.
            {1}: It started like any other day.
            | PANEL 1: The place where it happens, in the morning.
            | CAPTION: It started like any other day.
            PANEL 2: {1} and {2} at home.
            {2}: You have to come and *see* this.
            | PANEL 2: Close on {1}.
            | {1}: Until I heard something.
            PANEL 3: The street. {1} and {2} walk along.
            {1}: Where are we going?
            | PANEL 3: The street. {1} walks along.
            | {1}: What *was* that?
            PANEL 4: Close on {1}, surprised.
            {1}: I did *not* expect that.
            | PANEL 4: Something that wasn’t there yesterday.
            | PANEL 5: How it ends, close up.
            | CAPTION: Nobody expected that.
            """)
}
