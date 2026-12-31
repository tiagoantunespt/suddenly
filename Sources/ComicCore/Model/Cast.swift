import CoreGraphics
import Foundation

/// Somebody in the comic.
public struct CastMember: Codable, Equatable, Hashable, Sendable {
    /// In capitals, as the script has it.
    public var name: String
    /// Who they are in the story: the dad, a dog, the teacher.
    public var role: String
    /// What they look like: age, build, hair, clothes, colors.
    public var look: String
    /// Pictures of them, cut out of their photos, the one to use first. They stay in the comic's file:
    /// an image model or an agent only gets to see them when somebody asks it to draw.
    public var photos: [String]
    /// Who of the drawn actors plays them until there is a photo.
    public var player: Player?

    public init(name: String, look: String = "", role: String = "", photos: [String] = [], player: Player? = nil) {
        self.name = name
        self.look = look
        self.role = role
        self.photos = photos
        self.player = player
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try c.decode(String.self, forKey: .name), look: try c.decodeIfPresent(String.self, forKey: .look) ?? "",
            role: try c.decodeIfPresent(String.self, forKey: .role) ?? "",
            photos: try c.decodeIfPresent([String].self, forKey: .photos) ?? [],
            player: (try? c.decodeIfPresent(Player.self, forKey: .player)) ?? nil)
    }

    /// How tall they stand next to the others.
    public enum Build: String, Codable, Sendable { case grown, child, pet }
    public var build: Build { Self.build(role) ?? Self.build(look) ?? .grown }

    /// What a few words say about how big somebody is. nil when they don't.
    static func build(_ words: String) -> Build? {
        let said = Set(
            words.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter }.map(String.init))
        if !said.isDisjoint(with: pets) { return .pet }
        return said.isDisjoint(with: children) ? nil : .child
    }
    private static let pets: Set<String> = [
        "pet", "dog", "puppy", "cat", "kitten", "kitty", "hamster", "rabbit", "bunny", "parrot", "bird", "fish", "turtle", "tortoise",
        "pony", "mouse", "ferret", "lizard", "hen", "chicken", "duck",
        "cao", "cachorro", "cadela", "gato", "gata", "gatinho", "gatinha", "cachorrinho", "coelho", "passaro", "peixe", "tartaruga",
        "perro", "perra", "perrito", "gatito", "conejo", "pajaro", "pez", "tortuga",
        "chien", "chienne", "chat", "chatte", "chaton", "lapin", "oiseau", "poisson", "hund", "katze", "kater", "hase", "vogel", "fisch",
    ]
    private static let children: Set<String> = [
        "son", "daughter", "kid", "kids", "child", "boy", "girl", "baby", "toddler", "niece", "nephew", "grandson", "granddaughter",
        "grandchild", "student", "pupil",
        "filho", "filha", "crianca", "menino", "menina", "bebe", "neto", "neta", "aluno", "aluna", "sobrinho", "sobrinha", "hijo", "hija",
        "nino", "nina", "nieto", "nieta", "alumno", "alumna",
        "fils", "fille", "enfant", "garcon", "eleve", "sohn", "tochter", "kind", "junge", "madchen", "schuler", "schulerin",
    ]
}

/// The cast drawn side by side by an image model, so everything it draws later can be made to match.
public struct CastSheet: Codable, Equatable, Sendable {
    public var asset: String
    public var style: Illustrator.Style
    /// Who is on it, from left to right.
    public var names: [String]
    public init(asset: String, style: Illustrator.Style, names: [String]) {
        self.asset = asset
        self.style = style
        self.names = names
    }
}

extension Comic {
    public func member(_ name: String) -> CastMember? { cast.first { $0.name == name } }

    /// Takes on a cast somebody wrote down. Whoever was in it before keeps their photos, and whatever isn't said about them stays.
    public mutating func recast(_ new: [CastMember]) {
        let before = cast
        cast = new.map { n in
            guard let old = member(n.name) else { return n }
            return CastMember(
                name: n.name, look: n.look.isEmpty ? old.look : n.look, role: n.role.isEmpty ? old.role : n.role,
                photos: n.photos + old.photos.filter { !n.photos.contains($0) }, player: n.player ?? old.player)
        }
        // A drawing of the old them is no use for the new.
        if let s = sheet,
            s.names.contains(where: { n in
                guard let was = before.first(where: { $0.name == n }), let now = member(n) else { return true }
                return (was.look, was.role) != (now.look, now.role) || was.photos != now.photos
            })
        {
            sheet = nil
        }
    }

    /// Finds an actor for everybody who has neither a photo nor somebody to play them.
    public mutating func fillParts() {
        let free = cast.indices.filter { cast[$0].photos.isEmpty && cast[$0].player == nil }
        let about = { (m: CastMember) in m.role + " " + m.look }
        // Whoever we know something about goes first, or somebody we don't takes the part that was made for them.
        for i in free.filter({ !Player.named(in: about(cast[$0])).isEmpty }) + free.filter({ Player.named(in: about(cast[$0])).isEmpty }) {
            cast[i].player = .suited(to: about(cast[i]), but: cast.compactMap { $0.photos.isEmpty ? $0.player : nil })
        }
    }

    /// Who talks in the script, and can be seen doing it, without being in the cast.
    public var strangers: [String] {
        var out: [String] = []
        for l in Script(parsing: script).pages.flatMap(\.panels).flatMap(\.lines)
        where !l.offPanel && !l.speaker.isEmpty && member(l.speaker) == nil && !Self.nobody.contains(l.speaker) && !out.contains(l.speaker)
        { out.append(l.speaker) }
        return out
    }
    private static let nobody: Set<String> = [
        "VOICE", "VOICES", "EVERYBODY", "EVERYONE", "ALL", "BOTH", "CROWD", "NARRATOR", "RADIO", "TV", "PHONE", "VOZ", "VOZES", "TODOS",
        "TODAS", "AMBOS", "NARRADOR", "RÁDIO", "TELEFONE", "VOCES", "VOIX", "TOUS", "STIMME", "ALLE",
    ]

    /// Brings them into the cast. A name like MUM or ROBOT says who they are, too.
    public mutating func introduce(_ names: [String]) {
        for n in names where member(n) == nil { cast.append(CastMember(name: n, role: Player.named(in: n).isEmpty ? "" : n.lowercased())) }
        fillParts()
    }

    /// Whose name comes up in some words.
    public func named(in words: String) -> [String] { cast.map(\.name).filter { !$0.isEmpty && words.names($0) } }

    /// Gives somebody another name everywhere: in the script, on their balloons and in what the panels show.
    public mutating func rename(_ old: String, to new: String) {
        guard !old.isEmpty, !new.isEmpty, old != new else { return }
        for i in cast.indices where cast[i].name == old { cast[i].name = new }
        if let i = sheet?.names.firstIndex(of: old) { sheet?.names[i] = new }
        script = script.renaming(old, to: new)
        for i in pages.indices {
            pages[i].root.updateAllPanels { $0.note = $0.note.renaming(old, to: new) }
            for k in pages[i].elements.indices {
                switch pages[i].elements[k] {
                case .balloon(var b):
                    b.text = b.text.renaming(old, to: new)
                    if b.speaker == old { b.speaker = new }
                    pages[i].elements[k] = .balloon(b)
                case .sticker(var s):
                    if s.who == old {
                        s.who = new
                        pages[i].elements[k] = .sticker(s)
                    }
                case .effect: break
                }
            }
        }
    }
}

extension String {
    /// Whether somebody is mentioned here by name, however it is capitalized.
    func names(_ name: String) -> Bool { range(of: Self.word(name), options: [.regularExpression, .caseInsensitive]) != nil }

    /// The same without somebody's name.
    func without(_ name: String) -> String {
        name.isEmpty ? self : replacingOccurrences(of: Self.word(name), with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// Swaps one name for another, in capitals and as it stands in a sentence. “dad” in small letters is a word like any other, so it stays.
    func renaming(_ old: String, to new: String) -> String {
        let quoted = { (s: String) in NSRegularExpression.escapedTemplate(for: s) }
        return replacingOccurrences(of: Self.word(old.uppercased()), with: quoted(new.uppercased()), options: .regularExpression)
            .replacingOccurrences(of: Self.word(old.asName), with: quoted(new.asName), options: .regularExpression)
    }
    private static func word(_ s: String) -> String { "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: s))(?![\\p{L}\\p{N}])" }

    /// MARIA JOÃO as it stands in a sentence: Maria João.
    public var asName: String { self == uppercased() ? capitalized : self }
}
