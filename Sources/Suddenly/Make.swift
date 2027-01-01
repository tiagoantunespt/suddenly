import AppKit
import ComicCore

/// What is still to be done once a comic is open.
struct Order {
    /// What to write first. nil when there is a script already.
    var brief: Writer.Brief?
    var style = Illustrator.Style.clear, way = Guide.Way.drawn
    /// Somebody’s own pictures, in the order of the story.
    var pictures: [PictureSource] = []
    var usual = Staging.Setting(.home), tone = ""
    /// Whether it gets a cover and a back once there is something to make them from.
    var covers = false

    /// The same for somebody’s agent, who goes on with a comic that is open in Suddenly.
    static func request(
        for file: URL, to a: KnownAgent, _ b: Writer.Brief, style: Illustrator.Style, writing: Bool, hasPhotos: Bool, covers: Bool
    ) -> String {
        let known = "Look at them first (look_at, with cast), and keep them recognizable."
        var out =
            writing
            ? "Make a comic with Suddenly. The file is open there already, with its cast in it: \(file.path)\n\n"
            : "Draw the pictures for a comic in Suddenly. The file is open there already, with its script, its words and a note in every panel of what goes there: \(file.path)\n\n"
        out += AgentSetup.standard.means(for: a) + "\n\n"
        if writing {
            out += "If you have to know more about the story to make it good, ask me first, all at once.\n\n"
            out += "What happens in it: \(b.idea)\n\n" + (b.guidance.isEmpty ? "" : "What kind of story it is: \(b.guidance)\n\n")
            if b.storybook { out += Writer.Brief.toldBelow + "\n\n" }
            out +=
                "Write the script first, \(b.pages) page\(b.pages == 1 ? "" : "s") with \(b.panels == 1 ? "one panel" : "about \(b.panels) panels") on each. Tone: \(b.tone.lowercased()). Give everybody in the cast something to do.\n\n"
        }
        if writing && hasPhotos {
            out +=
                "Some of the cast have photos. \(known) Then put them into the panels with stage_cast, and draw something yourself only where that can’t show what happens."
        } else {
            out +=
                "Draw every panel yourself as vector art, in this style: \(style.name.lowercased())."
                + (hasPhotos ? " Some of the cast have photos. \(known)" : "")
        }
        if covers { out += " When the pages are done, put a cover and a back cover on it with change_pages." }
        return out + " Look at the finished pages and fix what isn’t right."
    }
}

extension Editor {
    /// Writes a comic if that is still to be done, then fills its panels and puts the covers on. It all undoes in one step.
    func make(_ order: Order) {
        guard order.brief != nil || order.way == .drawn || !order.pictures.isEmpty else { return }
        let step = "Make Comic"
        let merge = "drag-make-\(UUID().uuidString)"
        run(order.brief != nil ? "Writing" : order.way == .drawn ? "Drawing" : Self.reading(order.pictures)) { [self] report in
            var told: String?
            if let brief = order.brief {
                let (script, cast) = try await Writer(AI.shared.router).write(brief)
                try Task.checkCancellation()
                change(step, merge: merge) { c in
                    c.recast(cast)
                    c.follow(script, store: store)
                }
                if order.way == .cast {
                    doing("Placing the cast")
                    await putCast(
                        in: Set(comic.pages.flatMap { $0.root.panels.map(\.id) }), usual: order.usual, tone: order.tone, step: step,
                        merge: merge)
                }
            }
            if order.way == .own, !order.pictures.isEmpty {
                doing(Self.reading(order.pictures))
                place(await read(order.pictures, report), step, merge: merge)
                try Task.checkCancellation()
            }
            if order.way == .drawn, case let plan = drawPlan(.allEmpty), !plan.isEmpty {
                told = try await draw(plan, style: order.style, reletter: true, step: step, merge: merge, report: report)
                try Task.checkCancellation()
            }
            // With nothing in the panels yet, there is nothing to make a cover from either.
            if order.covers, comic.story.contains(where: { i in comic.pages[i].root.panels.contains { !comic.pages[i].isEmpty($0) } }) {
                doing("Making the cover")
                report(nil)
                let store = store
                try await workOut(step, merge: merge) { c in
                    for role in [Page.Role.cover, .back] { c.putOn(role, usual: order.usual, tone: order.tone, store: store) }
                }
            }
            if let told { say(comic.style.isBookish ? "\(told) \(Self.onward)" : told) }
        }
    }
    /// What to do with the pictures for a book, which aren’t in the book yet.
    static let onward = "File > Export saves them for your book, and the cover too."

    /// Puts the cast into panels, the way the script has it, and places the words again to suit.
    func putCast(in panels: Set<UUID>, usual: Staging.Setting = .init(.home), tone: String = "", step: String, merge: String? = nil) async {
        let before = comic
        let store = store
        let after = await Task.detached(priority: .userInitiated) {
            var c = before
            c.stage(panels, usual: usual, tone: tone, store: store)
            return c
        }.value
        if !Task.isCancelled { take(after, since: before, step, merge) }
    }

    /// Takes over pages that were worked on in the background. One that somebody has changed in the meantime stays the way they have it.
    func take(_ new: Comic, since old: Comic, _ step: String, _ merge: String? = nil) {
        change(step, merge: merge) { c in
            for (i, p) in new.pages.enumerated() where c.pages.indices.contains(i) && c.pages[i] == old.pages[i] { c.pages[i] = p }
            for m in new.cast {
                if let k = c.cast.firstIndex(where: { $0.name == m.name }), c.cast[k].player == nil { c.cast[k].player = m.player }
            }
        }
    }

    /// The cast goes into the panels that are selected, or into all that are empty.
    func stageCast() {
        let chosen = Set(selectedPanels.map(\.id))
        // The script doesn’t say who is on the covers, so those only get somebody when they are selected.
        let empty = comic.story.map { comic.pages[$0] }.flatMap { p in p.root.panels.filter(p.isEmpty).map(\.id) }
        let to = chosen.isEmpty ? Set(empty) : chosen
        guard !to.isEmpty else {
            say("Every panel has a picture already. Select the ones the cast should be in.")
            return
        }
        guard isFree() else { return }
        run("Placing the cast") { [self] _ in await putCast(in: to, step: "Place Cast") }
    }

    /// Arranges the selected panels anew: who is in them, how close we are, or where it is. Whatever isn’t said stays.
    func direct(who: [String]? = nil, shot: Staging.Shot? = nil, setting: Staging.Setting? = nil) {
        let ids = selectedPanels.map(\.id)
        let before = comic
        let on = page
        let store = store
        guard !ids.isEmpty, isFree() else { return }
        run("Placing the cast") { [self] _ in
            let after = await Task.detached(priority: .userInitiated) {
                var c = before
                for id in ids {
                    let there = on.who(in: id)
                    c.stage(
                        [id], .init(who: who ?? (there.isEmpty ? nil : there), shot: shot, setting: setting, keeps: setting == nil),
                        store: store)
                }
                return c
            }.value
            if !Task.isCancelled { take(after, since: before, "Arrange Panel") }
        }
    }
}

/// Addresses that start with suddenly:// come from web pages, which can be anybody’s. They fill things in and show things, and never start anything.
@MainActor
enum Links {
    static func open(_ url: URL) {
        var q: [String: String] = [:]
        // On the web a plus is a space, and a real one is written %2B.
        for i in URLComponents(string: url.absoluteString.replacingOccurrences(of: "+", with: "%20"))?.queryItems ?? [] {
            q[i.name] = i.value
        }
        switch url.host() {
        case "make":
            let template = q["template"].flatMap(StoryTemplate.named)
            let idea = String((q["idea"] ?? "").prefix(2000))
            if let template, idea.isEmpty {
                Guide.shared.go(.story)
                Guide.shared.pick(template)
            } else {
                Guide.shared.begin(
                    template ?? .idea, idea: idea, pages: q["pages"].flatMap(Int.init).map { min(12, max(1, $0)) },
                    style: q["style"].flatMap(Illustrator.Style.init(rawValue:)))
            }
            Welcome.show()
        case "agents": SettingsWindow.show(.agents)
        case "connect": SettingsWindow.show(.web)
        case "publish":
            let front = NSApp.orderedDocuments.compactMap { $0 as? ComicDocument }.first
            if let front, let w = front.windowControllers.first?.window {
                w.makeKeyAndOrderFront(nil)
                PublishPanel.show(for: front, over: w)
            } else {
                Welcome.show()
            }
        default: if NSApp.orderedDocuments.isEmpty { Welcome.show() }
        }
        NSApp.activate()
    }
}
