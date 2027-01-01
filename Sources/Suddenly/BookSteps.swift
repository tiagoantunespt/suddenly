import AppKit
import ComicCore
import SwiftUI

// Pictures for a book somebody wrote, in four steps. What happens in them is in BookGuide.swift.

/// A line of the plan that can be written over.
private struct Words: View {
    var ask: String, example = "", text: String, runsOn = false, set: (String) -> Void
    var body: some View {
        TextField(
            ask, text: Binding(get: { text }, set: { if $0 != text { set($0) } }), prompt: Text(example),
            axis: runsOn ? .vertical : .horizontal
        ).labelsHidden()
    }
}

// MARK: 1. Which book

struct BookStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    var book: BookPlan
    /// As wide as the longest question, so that all answers start in the same place.
    private static let asks: CGFloat = 66

    var body: some View {
        let c = editor.comic
        VStack(alignment: .leading, spacing: 0) {
            Heading("Is this your book?", facts)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 9) {
                GridRow {
                    Text("Title").frame(width: Self.asks, alignment: .leading)
                    Words(ask: "Title", example: "What it is called", text: c.title == "Untitled" ? "" : c.title) { s in
                        guide.change("Change Title", merge: "title") { c, _ in c.title = s.isEmpty ? "Untitled" : s }
                    }
                }
                GridRow {
                    Text("Written by")
                    Words(ask: "Written by", example: "The name that goes on the cover", text: c.author ?? "") { s in
                        guide.change("Change Author", merge: "author") { c, _ in c.author = s.isEmpty ? nil : s }
                    }
                }
            }.textFieldStyle(.roundedBorder).padding(.top, 20)
            Text("How will it be printed?").font(.headline).padding(.top, 28).padding(.bottom, 12)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 9) {
                GridRow {
                    Text("Page size").frame(width: Self.asks, alignment: .leading)
                    Picker("Page size", selection: Binding(get: { c.size }, set: guide.resize)) {
                        ForEach(sizes, id: \.self) { s in
                            Text(s == book.text.size ? "\(s.inches), as in your PDF" : s.inches).tag(s)
                        }
                    }.labelsHidden().fixedSize()
                }
                GridRow {
                    Text("Printed in")
                    Picker("Printed in", selection: Binding(get: { c.volume?.paper }, set: guide.print)) {
                        ForEach(Volume.Paper.allCases, id: \.self) { Text($0.name).tag(Volume.Paper?.some($0)) }
                        Divider()
                        Text("Nothing, it’s an ebook").tag(Volume.Paper?.none)
                    }.labelsHidden().fixedSize()
                }
                if let v = c.volume {
                    GridRow {
                        Text("Pages")
                        Words(ask: "Pages", example: "240", text: v.pages > 0 ? String(v.pages) : "") { s in
                            let n = s.compactMap(\.wholeNumberValue).prefix(4).reduce(0) { $0 * 10 + $1 }
                            guide.change("Change Page Count", merge: "count") { c, p in
                                c.volume?.pages = n
                                p.book?.isCounted = true
                            }
                        }.textFieldStyle(.roundedBorder).frame(width: 64)
                    }
                }
            }
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline) {
                Label("It stays on this Mac until you say otherwise.", systemImage: "lock").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Another PDF…") { guide.chooseBook() }
            }
        }
    }

    private var facts: String {
        let chapters = book.text.chapters.count
        let all = [
            book.text.pages.count == 1 ? "one page" : "\(book.text.pages.count) pages", chapters > 1 ? "\(chapters) chapters" : "",
            book.text.length,
        ].filter { !$0.isEmpty }
        return "\(book.file.lastPathComponent): \(all.formatted())."
    }

    private var sizes: [PageSize] {
        let all = PageSize.books + [editor.comic.size, book.text.size]
        return all.enumerated().filter { i, s in !all[..<i].contains(s) }.map(\.element)
    }

    private var note: String {
        let c = editor.comic
        guard let v = c.volume else { return "Then its pictures can be in color, and it needs no back cover." }
        guard v.pages > 0 else { return "How many pages will the printed book have? The cover has to go around all of them." }
        if let why = v.obstacle(c.size) { return why }
        return
            (book.isGuessed(in: c.size) ? "The number of pages is a guess from the number of words. Change it once you know better. " : "")
            + "The spine of the cover gets \(PageSize.short(v.spine)) inches wide."
            + (v.paper.isBlack ? " Pictures inside are drawn in black, and the cover in color." : "")
    }
}

// MARK: 2. What is drawn

struct ScenesStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    var book: BookPlan
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if book.ideas.scenes.isEmpty {
                Heading("What should be drawn?", "Somebody reads the book and suggests scenes and covers. You choose.")
                asking
                Spacer(minLength: 0)
            } else {
                Heading("What should be drawn?", "Tick the ones you want, and change what isn’t right. The page is on the left.")
                list
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay {
            if let w = editor.work { Busy(title: w.title, line: "A long book takes a few minutes.") { editor.cancelWork() } }
        }
    }

    // MARK: Who reads it

    @ViewBuilder private var asking: some View {
        VStack(alignment: .leading, spacing: 10) {
            WayRow(
                on: guide.reads == .model,
                name: ai.canGenerate && ai.maker == .key ? "\(ai.readerName) reads it" : "Suddenly’s AI reads it",
                line: ai.canGenerate
                    ? "\(ai.price(reading: book.text)) You see where the book goes before it does."
                    : "You see where the book goes, and what it costs, before it does."
            ) {
                guide.reader = .model
            } more: {
                if !ai.canGenerate { PictureSetup() } else if Maker.allCases.filter(ai.isReady).count > 1 { MakerMenu().labelsHidden() }
            }
            WayRow(
                on: guide.reads == .agent, name: guide.agent.map { "\($0.name) reads it" } ?? "Claude or another agent reads it",
                line: handing
            ) {
                guide.reader = .agent
                guide.callAgent()
            } more: {
                AgentChoice(guide: guide)
            }
            WayRow(
                on: guide.reads == .writer, name: "I know what I want", line: "You describe the scenes, and the book goes nowhere."
            ) {
                guide.reader = .writer
            } more: {
                Button("Describe a Scene") { guide.addScene() }
            }
        }
        if guide.reads != .writer {
            VStack(alignment: .leading, spacing: 7) {
                Text("Anything they should know?").font(.headline)
                Words(
                    ask: "Anything they should know?", example: "More of the sea than of people, and no faces.", text: book.wishes,
                    runsOn: true
                ) { s in
                    guide.change("Change Wishes", merge: "wishes") { $1.book?.wishes = s }
                }.textFieldStyle(.roundedBorder).lineLimit(1...3)
            }.padding(.top, 8)
        }
    }

    private var handing: String {
        guard let a = guide.agent ?? guide.agents.first else {
            return "You choose there, and what it draws opens here. Its maker gets to see the book."
        }
        return
            (guide.opens(a) ? "You send it your request, which is written already." : "Your request is copied for you to paste.")
            + " You choose there, and what it draws opens here. Its maker gets to see the book."
    }

    // MARK: What there is to choose from

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollViewReader { all in
                ScrollView {
                    VStack(spacing: 8) { ForEach(book.ideas.scenes) { SceneRow(guide: guide, scene: $0, book: book).id($0.id) } }
                }
                .scrollBounceBehavior(.basedOnSize)
                // One that was added by hand is the last, and is there to be written.
                .onChange(of: book.ideas.scenes.count) { if let s = book.ideas.scenes.last, s.shows.isEmpty { all.scrollTo(s.id) } }
            }
            HStack(spacing: 10) {
                Button("Add a Scene") { guide.addScene() }
                if ai.canGenerate {
                    Button(book.wasRead ? "Suggest More…" : "Get Suggestions…") { guide.haveItRead() }.disabled(editor.work != nil)
                }
                Spacer()
                Text("\(book.chosen.count) of \(book.ideas.scenes.count) chosen").foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

/// A moment in the book, and whether it is going to be drawn.
private struct SceneRow: View {
    @ObservedObject var guide: Guide
    var scene: Ideas.Scene, book: BookPlan
    @FocusState private var isTyping: Bool

    var body: some View {
        let on = book.chosen.contains(scene.id)
        let isShown = guide.shownScene?.id == scene.id
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Toggle(
                "Draw this one",
                isOn: Binding(
                    get: { on },
                    set: { now in
                        guide.change("Choose Scenes") { _, p in
                            if now { p.book?.chosen.insert(scene.id) } else { p.book?.chosen.remove(scene.id) }
                        }
                    })
            ).labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if scene.passage.isEmpty { page } else { Text(place).lineLimit(1) }
                    Spacer(minLength: 0)
                    if book.new.contains(scene.id) {
                        Text("New").fontWeight(.semibold).foregroundStyle(Color(cgColor: Ink.black.cgColor)).padding(.horizontal, 6)
                            .background(Color(cgColor: Ink.yellow.cgColor))
                    }
                }.font(.callout).foregroundStyle(.secondary)
                Words(
                    ask: "What the picture shows", example: "Who is there, what they do, and where that is.", text: scene.shows,
                    runsOn: true
                ) { s in
                    guide.change("Change Scene", merge: "shows-\(scene.id)") { _, p in
                        p.book?.change(scene: scene.id) { $0.shows = s }
                        // Nobody changes the words of something they don’t want.
                        p.book?.chosen.insert(scene.id)
                    }
                }.textFieldStyle(.plain).opacity(on ? 1 : 0.7).focused($isTyping)
                if !scene.passage.isEmpty {
                    Text("“\(scene.passage)”").font(.callout).italic().foregroundStyle(.secondary).lineLimit(2)
                }
                ForEach(Ideas.Doubt.allCases.filter(scene.doubts.contains), id: \.self) { d in
                    Label(d.words, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(isShown ? Color(cgColor: Ink.yellow.cgColor).opacity(0.16) : .primary.opacity(0.001))
        .overlay(
            Rectangle().strokeBorder(Color.rule.opacity(isShown ? 0.75 : 0.28), lineWidth: isShown ? 1.8 : 1.2).allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        // It stays on the left until somebody points at another one, so that it can be read.
        .onHover { if $0 { guide.pointedScene = scene.id } }
        .onAppear { if scene.shows.isEmpty { isTyping = true } }
    }

    private var place: String {
        guard let n = scene.page else { return "Somewhere in the book" }
        return ["Page \(book.text.printed(n) ?? n)", book.text.chapter(at: n)?.name].compactMap { $0 }.joined(separator: ", ")
    }

    private var page: some View {
        HStack(spacing: 5) {
            Text("For page")
            Words(ask: "For page", example: "41", text: scene.page.map { String(book.text.printed($0) ?? $0) } ?? "") { s in
                let n = s.compactMap(\.wholeNumberValue).prefix(4).reduce(0) { $0 * 10 + $1 }
                guide.change("Change Page Number", merge: "page-\(scene.id)") { _, p in
                    p.book?.change(scene: scene.id) { $0.page = n > 0 ? book.text.file(n) : nil }
                }
            }.textFieldStyle(.roundedBorder).frame(width: 48)
        }
    }
}

extension Ideas.Doubt {
    var words: String {
        switch self {
        case .made: "These words aren’t in the book."
        case .tells: "It may give away the end."
        case .differs: "The book seems to say it differently."
        }
    }
}

// MARK: 3. What goes around it

struct BookCoverStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    var book: BookPlan

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Heading("What’s on the cover?")
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(book.ideas.covers) { CoverRow(guide: guide, cover: $0, on: book.cover == $0.id) }
                    HStack(spacing: 8) {
                        Chip("My own idea", on: false) { guide.addCover() }
                        Chip("No cover", on: book.cover == nil) { guide.change("Choose a Cover") { $1.book?.cover = nil } }
                    }.padding(.top, 2)
                }
                if book.cover != nil {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("In which letters?").font(.headline)
                        TitleTiles(
                            title: editor.comic.title, now: editor.comic.style.titles ?? .classic, across: 3,
                            kinds: TitleStyle.allCases.filter { $0 != .comic }, height: 52
                        ) { kind in
                            guide.change("Change Title Style") { c, p in
                                c.style.titles = kind
                                p.chosen.insert(.titles)
                            }
                        }
                    }
                    if editor.comic.volume != nil { blurb }
                }
            }.padding(.bottom, 6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay { if let w = editor.work { Busy(title: w.title) { editor.cancelWork() } } }
    }

    private var blurb: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What does it say at the back?").font(.headline)
            QuietText(
                text: Binding(
                    get: { book.blurb }, set: { s in guide.change("Change Back Cover", merge: "blurb") { $1.book?.blurb = s } }),
                example: "Who it is about, and what they stand to lose. Without the end.", label: "What it says at the back"
            )
            .frame(height: 104).padding(8).background(Color(nsColor: .textBackgroundColor)).overlay(
                Rectangle().strokeBorder(Color.rule.opacity(0.4), lineWidth: 1.2))
        }
    }
}

private struct CoverRow: View {
    @ObservedObject var guide: Guide
    var cover: Ideas.Cover, on: Bool
    @FocusState private var isTyping: Bool

    var body: some View {
        Group {
            if on {
                VStack(alignment: .leading, spacing: 4) {
                    Words(
                        ask: "What is on the cover", example: "A lighthouse at night, with light in one window.", text: cover.shows,
                        runsOn: true
                    ) { s in
                        guide.change("Change Cover", merge: "cover-\(cover.id)") { _, p in p.book?.change(cover: cover.id) { $0.shows = s }
                        }
                    }.textFieldStyle(.plain).focused($isTyping).onAppear { if cover.shows.isEmpty { isTyping = true } }
                    promise
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button {
                    guide.change("Choose a Cover") { $1.book?.cover = cover.id }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cover.shows.isEmpty ? "Nothing yet" : cover.shows).fixedSize(horizontal: false, vertical: true)
                        promise
                    }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).modifier(Taken(on: on)).accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var promise: some View {
        if !cover.promises.isEmpty {
            Text(cover.promises).font(.callout).opacity(0.72).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: 4. Who draws it

struct ArtStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    var book: BookPlan
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared

    var body: some View {
        let people = book.commission.people(of: editor.comic.cast)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Heading("Who makes the pictures?", what)
                Flow(spacing: 7) {
                    ForEach(Scout.styles, id: \.self) { s in
                        Chip(s.name, on: guide.plan.style == s) {
                            guide.change("Change Style") { c, p in
                                p.style = s
                                p.chosen.insert(.style)
                                c.style.look = s.look
                            }
                        }
                    }
                }
                if !people.isEmpty {
                    Flow(spacing: 7) {
                        Text("Check how they look:").padding(.vertical, 6)
                        ForEach(people.map(\.name), id: \.self) { Looks(casting: casting, name: $0) }
                    }
                }
                VStack(alignment: .leading, spacing: 9) { ways }
                if guide.best == .drawn || guide.best == .agent {
                    Text("Amazon asks writers to say so when pictures were made with AI, covers included.").font(.callout)
                        .foregroundStyle(.secondary)
                }
            }.padding(.bottom, 6)
        }.scrollBounceBehavior(.basedOnSize)
    }

    private var what: String {
        let n = book.commission.scenes.filter { !$0.shows.isEmpty }.count
        let all = [n == 0 ? nil : n == 1 ? "One picture" : "\(n) pictures", book.cover == nil ? nil : n == 0 ? "A cover" : "a cover"]
            .compactMap { $0 }
        return all.isEmpty ? "Nothing is chosen yet. Tick a scene, or choose a cover." : "\(all.formatted()) for “\(editor.comic.title)”."
    }

    @ViewBuilder private var ways: some View {
        WayRow(
            on: guide.best == .drawn, name: ai.canGenerate && ai.maker == .key ? "An image model paints them" : "Suddenly’s AI paints them",
            line: painting
        ) {
            guide.way = .drawn
            guide.handover = ""
        } more: {
            if !ai.canGenerate { PictureSetup() } else if Maker.allCases.filter(ai.isReady).count > 1 { MakerMenu().labelsHidden() }
        }
        WayRow(
            on: guide.best == .agent, name: guide.agent.map { "\($0.name) draws them" } ?? "Claude or another agent draws them",
            line: "Simpler than a painting. It can look things up in your book, and then its maker gets to see that."
        ) {
            guide.way = .agent
            guide.callAgent()
        } more: {
            AgentChoice(guide: guide)
        }
        WayRow(
            on: guide.best == .cast, name: "Our actors play them",
            line: "Cheerful figures, for small children. They only stand there, and there are few of them. Free, and made on this Mac."
        ) { guide.way = .cast }
        WayRow(
            on: guide.best == .own, name: "I’ll add my own",
            line: guide.mine.isEmpty
                ? "Every page gets a note of what goes there. Drop them here, or there later."
                : "\(guide.mine.count) picture\(guide.mine.count == 1 ? "" : "s") to go in, in this order."
        ) {
            guide.way = .own
        } more: {
            HStack {
                Button("Choose Pictures…") {
                    guide.mine += PictureSource.choose("Choose pictures for the pages, in the order of the book.", folders: true)
                }
                if !guide.mine.isEmpty { Button("Remove Them") { guide.mine = [] } }
            }
        }
    }

    private var painting: String {
        let like = "Only the descriptions go there, not the book."
        return ai.canGenerate ? "\(like) \(ai.price(painting: guide.pictures))" : like
    }
}

/// Somebody in the pictures. Everybody has to look the way the writer sees them, and that is cheaper to put right before than after.
private struct Looks: View {
    @ObservedObject var casting: Casting
    var name: String
    @State private var isOpen = false
    var body: some View {
        Chip(name.asName, on: false) { isOpen = true }.help("How \(name.asName) looks in the pictures").popover(
            isPresented: $isOpen, arrowEdge: .bottom
        ) { Description(casting: casting, name: name) }
    }
}
