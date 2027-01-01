import Foundation

// Pictures for a book somebody wrote. The book stays what it is. What is made here is a comic with a page for every picture, in the size of the
// book, and a cover around them.

/// What somebody chose to have drawn for their book.
public struct Commission: Equatable, Sendable {
    public var scenes: [Ideas.Scene]
    /// What is on the front. nil when there isn't going to be a cover.
    public var cover: String?
    /// What it says at the back.
    public var blurb: String

    public init(scenes: [Ideas.Scene] = [], cover: String? = nil, blurb: String = "") {
        self.scenes = scenes
        self.cover = cover
        self.blurb = blurb
    }

    /// How many pictures that makes. A cover nobody has described yet is only its title.
    public var count: Int { scenes.filter { !$0.shows.isEmpty }.count + (cover?.isEmpty == false ? 1 : 0) }

    /// Whoever is in one of them.
    public func people(of cast: [CastMember]) -> [CastMember] {
        let said = (scenes.map(\.shows) + [cover ?? ""]).joined(separator: "\n")
        return cast.filter { said.names($0.name) }
    }
}

extension Comic {
    /// Gets a page for every scene, with a note of what goes there, and the cover. What it is called, who it is by, how large it is and who is in
    /// it has been settled before. With `staged`, drawn actors take the places of the people until somebody draws something better.
    public func commissioned(_ c: Commission, for book: Manuscript, staged: Bool = false, store: AssetStore) -> Comic {
        var out = self
        out.cast = c.people(of: cast)
        let scenes = c.scenes.filter { !$0.shows.isEmpty }.enumerated().sorted { ($0.1.page ?? .max, $0.0) < ($1.1.page ?? .max, $1.0) }
        out.script = Script(pages: scenes.map { .init(panels: [.init(description: $0.1.note(in: book))]) }).text
        out.pages = []
        out.follow(Script(parsing: out.script), store: store)
        for i in out.pages.indices {
            for p in out.pages[i].root.panels {
                out.pages[i].root.updatePanel(p.id) {
                    $0.border = .none
                    $0.bleeds = true
                }
            }
        }
        if staged {
            out.fillParts()
            out.stage(Set(out.pages.flatMap { $0.root.panels.map(\.id) }), store: store)
        } else {
            out.style.look = .original
        }
        guard let cover = c.cover else { return out }
        out.putOn(.cover, showing: staged ? nil : cover, store: store)
        if staged, let i = out.front { for p in out.pages[i].root.panels { out.pages[i].root.updatePanel(p.id) { $0.note = cover } } }
        // An ebook has nothing but a front.
        if volume != nil { out.putOn(.back, saying: c.blurb.isEmpty ? nil : c.blurb, showing: staged ? nil : "", store: store) }
        return out
    }
}

extension Ideas.Scene {
    /// What to draw, and the page it is for, by the number that is printed there.
    func note(in book: Manuscript) -> String {
        let text = shows.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return page.map { "For page \(book.printed($0) ?? $0). \(text)" } ?? text
    }
}
