import Foundation

// A comic bound like a book: a cover in front, one at the back, and the story in between. The script only knows the story,
// so whatever goes by the script has to ask here which of its pages it is looking at.

extension Comic {
    /// Where the pages of the story are, in the order the script has them.
    public var story: [Int] { pages.indices.filter { pages[$0].role == nil } }
    public var front: Int? { pages.firstIndex { $0.role == .cover } }
    public var back: Int? { pages.firstIndex { $0.role == .back } }

    /// Which page of the story this one is, counted from nought the way `Script.pages` is. nil for a cover.
    public func storyPage(_ i: Int) -> Int? {
        guard pages.indices.contains(i), pages[i].role == nil else { return nil }
        return pages[..<i].filter { $0.role == nil }.count
    }

    /// What the script has for a page. Nothing, for a cover.
    public func written(_ i: Int, in script: Script) -> Script.Page? {
        storyPage(i).flatMap { script.pages.indices.contains($0) ? script.pages[$0] : nil }
    }

    /// What people call a page. Covers don't count, so page 1 is where the story starts.
    public func name(of i: Int) -> String {
        guard pages.indices.contains(i) else { return "" }
        switch pages[i].role {
        case .cover: return "Cover"
        case .back: return "Back cover"
        case nil: return "Page \((storyPage(i) ?? i) + 1)"
        }
    }

    /// The same within a sentence: page 3, the back cover.
    public func place(of i: Int) -> String { (storyPage(i) == nil ? "the " : "") + name(of: i).lowercased() }

    /// Puts the covers where they belong, however the pages were moved about: one in front, one at the back.
    /// A second one becomes a page like any other, and there is always a page between them.
    public mutating func bind() {
        guard pages.contains(where: { $0.role != nil }) else { return }
        var front: Page?
        var back: Page?
        var story: [Page] = []
        for var p in pages {
            if p.role == .cover, front == nil {
                front = p
            } else if p.role == .back, back == nil {
                back = p
            } else {
                p.role = nil
                story.append(p)
            }
        }
        if story.isEmpty { story = [blankPage] }
        pages = [front].compactMap { $0 } + story + [back].compactMap { $0 }
    }
}
