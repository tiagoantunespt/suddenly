import AppKit
import ComicCore
import SwiftUI

/// What a step asks, in the letters of a sound effect.
struct Heading: View {
    var ask: String, line = ""
    init(_ ask: String, _ line: String = "") {
        self.ask = ask
        self.line = line
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(ask).font(.custom(LetteringFonts.effectFamily, size: 27)).accessibilityAddTraits(.isHeader)
            if !line.isEmpty { Text(line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

// MARK: 1. What kind of story

struct StoryStep: View {
    @ObservedObject var guide: Guide
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Heading("What are we making?")
                Spacer()
                Button("Pictures for a Book…") { guide.chooseBook() }.help(
                    "You wrote it, and it needs a cover or a few pictures. Choose it as a PDF, or drop it on this window.")
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(StoryCard.size.width), spacing: 12, alignment: .top), count: 3),
                alignment: .leading, spacing: 12
            ) {
                ForEach(StoryTemplate.all) { t in StoryCard(guide: guide, template: t) }
            }
        }
    }
}

private struct StoryCard: View {
    static let size = CGSize(width: 160, height: 92)
    @ObservedObject var guide: Guide
    var template: StoryTemplate
    @State private var art: CGImage?
    private static var drawn: [String: CGImage] = [:]
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let on = guide.pointed == template
        let chosen = guide.plan.isChosen && guide.plan.template == template
        let ink = Color(cgColor: Ink.black.cgColor)
        Button {
            guide.pick(template)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                ZStack {
                    Color(cgColor: Ink.yellow.cgColor)
                    if let art = art ?? Self.drawn[template.id] { Image(decorative: art, scale: 2) }
                }
                .frame(width: Self.size.width, height: Self.size.height).clipped()
                .overlay(Rectangle().strokeBorder(ink, lineWidth: 2))
                .background {
                    if on || chosen {
                        Rectangle().fill(chosen ? Color(cgColor: Ink.yellow.cgColor) : ink).overlay(
                            Rectangle().strokeBorder(ink, lineWidth: 1.5)
                        ).offset(x: 4, y: 4)
                    }
                }
                .offset(x: on && !still ? -2 : 0, y: on && !still ? -2 : 0)
                Text(template.name).fontWeight(.semibold).padding(.top, 5)
                Text(template.line).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            .frame(width: Self.size.width, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.1), value: on)
        .onHover { if $0 { guide.pointed = template } else if guide.pointed == template { guide.pointed = nil } }
        .accessibilityLabel("\(template.name). \(template.line)").accessibilityAddTraits(chosen ? .isSelected : [])
        .task {
            guard Self.drawn[template.id] == nil else { return }
            let cover = template.cover
            let size = Self.size
            let new = await Task.detached(priority: .userInitiated) { cover.picture(size, scale: 2) }.value
            Self.drawn[template.id] = new
            art = new
        }
    }
}

// MARK: 2. Who is in it

struct CastStep: View {
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading("Who’s in it?", "Drop a photo on anybody, or one of everybody together. Without one, an actor plays them.")
            ScrollView { CastCards(editor: editor, casting: casting, width: 160, across: 3).padding(.bottom, 8) }.scrollBounceBehavior(
                .basedOnSize)
            CastingNews(casting: casting)
            KnownPeople(casting: casting)
            Label("Photos stay on this Mac, unless you ask an AI to draw with them.", systemImage: "lock").font(.callout).foregroundStyle(
                .secondary)
        }
    }
}

// MARK: 3. How it looks

struct LookStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    private static let tile = CGSize(width: 117, height: 104)

    var body: some View {
        let plan = guide.plan
        let star = guide.casting.cast.first ?? StoryTemplate.idea.cast[0]
        VStack(alignment: .leading, spacing: 0) {
            Heading("How should it look?").padding(.bottom, 14)
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(Self.tile.width), spacing: 12, alignment: .top), count: 4), alignment: .leading,
                spacing: 12
            ) {
                ForEach(Array(Illustrator.Style.comic.enumerated()), id: \.element) { i, s in
                    StyleTile(
                        style: s, star: star, on: plan.style == s, base: editor.comic.style, card: i, size: Self.tile, store: editor.store
                    ) {
                        guide.change("Change Style") { c, p in
                            p.style = s
                            p.chosen.insert(.style)
                            c.style.look = s.look
                        }
                    }
                }
            }
            Text("And how should it feel?").font(.headline).padding(.top, 24).padding(.bottom, 10)
            Flow(spacing: 8) {
                ForEach(Writer.tones, id: \.self) { t in
                    Chip(t, on: plan.tone == t) {
                        guide.change("Change Mood") { _, p in
                            p.tone = t
                            p.chosen.insert(.tone)
                        }
                    }
                }
            }
            Text("What kind of book?").font(.headline).padding(.top, 24).padding(.bottom, 10)
            HStack(spacing: 8) {
                Chip("Comic", on: !guide.isStorybook) { guide.tellStories(false) }.help(
                    "Several pictures to a page, with the words in them")
                Chip("Storybook", on: guide.isStorybook) { guide.tellStories(true) }.help("A picture to a page, with the words under it")
                Picker(
                    "Page",
                    selection: Binding(
                        get: { editor.comic.size },
                        set: { s in
                            guide.change("Change Page") { c, p in
                                p.resize(s, &c)
                                p.chosen.insert(.size)
                            }
                        })
                ) { ForEach(PageSize.all, id: \.self) { Text($0.name).tag($0) } }
                .labelsHidden().fixedSize().padding(.leading, 8)
                Toggle(
                    "With a cover",
                    isOn: Binding(get: { guide.getsCovers }, set: { on in guide.change("Change Cover") { $1.covers = on } })
                )
                .help("One in front, with the title, and one at the back").padding(.leading, 8)
            }
        }
    }
}

/// The star of the story, drawn one way.
private struct StyleTile: View {
    var style: Illustrator.Style, star: CastMember, on: Bool, base: ComicStyle, card: Int, size: CGSize, store: AssetStore,
        action: () -> Void
    @State private var hover = false
    var body: some View {
        let ink = Color(cgColor: Ink.black.cgColor)
        var look = base
        look.look = style.look
        return Button(action: action) {
            VStack(spacing: 6) {
                Portrait(member: star, style: look, card: card, size: size, store: store)
                    .overlay(Rectangle().strokeBorder(ink, lineWidth: 2))
                    .background {
                        if on || hover {
                            Rectangle().fill(on ? Color(cgColor: Ink.yellow.cgColor) : ink).overlay(
                                Rectangle().strokeBorder(ink, lineWidth: 1.5)
                            ).offset(x: 4, y: 4)
                        }
                    }
                Text(style.name).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? .primary : .secondary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityLabel(style.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One of a few words to choose from.
struct Chip: View {
    var name: String, on: Bool, action: () -> Void
    @State private var hover = false
    init(_ name: String, on: Bool, action: @escaping () -> Void) {
        self.name = name
        self.on = on
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(name).foregroundStyle(on ? Color(cgColor: Ink.black.cgColor) : .primary).padding(.horizontal, 11).padding(.vertical, 6)
                .background(on ? Color(cgColor: Ink.yellow.cgColor) : .primary.opacity(hover ? 0.07 : 0.001))
                .overlay(
                    Rectangle().strokeBorder(
                        on ? Color(cgColor: Ink.black.cgColor) : .rule.opacity(hover ? 0.7 : 0.4), lineWidth: on ? 2 : 1.4)
                ).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Things beside each other, on as many lines as it takes.
struct Flow: Layout {
    var spacing: CGFloat
    private func rows(_ width: CGFloat, _ views: Subviews) -> [CGRect] {
        var out: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var tall: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width {
                x = 0
                y += tall + spacing
                tall = 0
            }
            out.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + spacing
            tall = max(tall, s.height)
        }
        return out
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(p.width ?? .infinity, subviews)
        return CGSize(width: r.map(\.maxX).max() ?? 0, height: r.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, rows(b.width, subviews)) {
            v.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: .unspecified)
        }
    }
}

// MARK: 4. What happens

struct ScriptStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared

    /// A lesson is asked about bit by bit. Everything else starts from one thing that happens.
    private var asksInParts: Bool { guide.plan.template.blanks.count > 2 }
    private var canAsk: Bool { ai.canGenerate || guide.agent != nil }

    var body: some View {
        let blanks = guide.plan.template.blanks
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Heading("What happens?")
                Spacer()
                if !asksInParts { Button("Surprise Me") { guide.surprise() }.help("Another idea, with the people you have") }
            }
            if !asksInParts { IdeaBalloon(guide: guide, editor: editor) }
            if !blanks.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 7) {
                    ForEach(blanks) { b in
                        GridRow {
                            Text(b.ask)
                            Answer(guide: guide, blank: b)
                        }
                    }
                }
            }
            asking
            script
        }
    }

    // MARK: Having it written

    private var asking: some View {
        HStack(spacing: 10) {
            if canAsk {
                HelperMenu(guide: guide)
                Stepper(
                    value: Binding(
                        get: { guide.plan.pages },
                        set: { n in
                            guide.change("Change Length", merge: "length") { _, p in
                                p.pages = n
                                p.chosen.insert(.pages)
                            }
                        }), in: 1...Plan.most(editor.comic)
                ) {
                    Text(guide.plan.pages == 1 ? "1 page" : "\(guide.plan.pages) pages").monospacedDigit().frame(
                        minWidth: 52, alignment: .trailing)
                }
                Spacer(minLength: 0)
                if let a = guide.agent {
                    Button(guide.opens(a) ? "Open \(a.name)" : "Copy the Request") { guide.handOver(to: a, writing: true) }.disabled(
                        guide.said.isEmpty
                    ).help("\(a.name) writes and draws it, in a comic that opens here")
                } else {
                    Chip("Write It", on: guide.isUnwritten) { guide.write() }.disabled(guide.said.isEmpty || editor.work != nil).help(
                        "Turns what you said into a script. You can change it afterwards.")
                }
            } else {
                Text("Write it below, or let somebody else:").foregroundStyle(.secondary)
                Menu("Have It Written") { SetupChoices() }.fixedSize()
                Spacer(minLength: 0)
            }
        }
        .frame(height: 24)
    }

    // MARK: The script itself

    private var script: some View {
        let s = Script(parsing: editor.comic.script)
        let untouched = editor.comic.script == guide.plan.filled
        let idle = guide.idle
        let strangers = editor.comic.strangers
        let counts = [(s.pages.count, "page"), (s.pages.reduce(0) { $0 + $1.panels.count }, "panel")].map {
            "\($0) \($1)\($0 == 1 ? "" : "s")"
        }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 0) {
            ScriptEditor(editor: editor)
                .overlay { if let w = editor.work { Busy(title: w.title) { editor.cancelWork() } } }
            Rectangle().fill(Color.rule.opacity(0.18)).frame(height: 1)
            HStack {
                if !strangers.isEmpty {
                    Text("\(strangers.map(\.asName).formatted()) \(strangers.count == 1 ? "isn’t" : "aren’t") in the cast.").lineLimit(1)
                    Button(strangers.count == 1 ? "Add \(strangers[0].asName)" : "Add Them") { guide.casting.introduce() }.buttonStyle(
                        .link
                    ).fixedSize()
                } else {
                    Text(
                        idle.isEmpty
                            ? (untouched ? "Ready to use, and every word can be changed." : "")
                            : "\(idle.map(\.asName).formatted()) \(idle.count == 1 ? "isn’t" : "aren’t") in the script yet."
                    ).lineLimit(1)
                }
                Spacer()
                Text(counts)
            }
            .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.vertical, 6)
        }
        .background(Color(nsColor: .textBackgroundColor)).overlay(Rectangle().strokeBorder(Color.rule.opacity(0.75), lineWidth: 1.6))
        .frame(maxHeight: .infinity)
    }

}

/// Somebody is at work on what is below it.
struct Busy: View {
    var title: String, line = "", stop: () -> Void
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(title)
                Button("Stop", action: stop)
            }
            if !line.isEmpty { Text(line).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 9).background(Color(nsColor: .windowBackgroundColor)).overlay(
            Rectangle().strokeBorder(Color.rule.opacity(0.75), lineWidth: 1.6)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .textBackgroundColor).opacity(0.75))
    }
}

/// Whatever is written here, somebody on the page says it.
private struct IdeaBalloon: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    var body: some View {
        let ink = Color(cgColor: Ink.black.cgColor)
        let t = guide.plan.template
        QuietText(
            text: Binding(get: { guide.plan.idea }, set: { s in guide.change("Change Idea", merge: "idea") { _, p in p.idea = s } }),
            example: t.ideas(t.parts(for: editor.comic.cast)).first ?? t.line,
            label: "What happens in the comic", font: LetteringFonts.font(LetteringFonts.defaultFamily, size: 16),
            color: NSColor(cgColor: Ink.black.cgColor)!, starts: true
        )
        .environment(\.colorScheme, .light)
        .padding(.horizontal, 10).padding(.vertical, 11).frame(height: 76)
        .background(Speech().fill(.white)).overlay(
            Speech().stroke(ink, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round)).allowsHitTesting(false))
    }
}

/// A speech balloon whose tail reaches over to the page beside it.
private struct Speech: Shape {
    func path(in r: CGRect) -> Path {
        let k: CGFloat = 18
        let tip = CGPoint(x: r.minX - 40, y: r.maxY + 10)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + k, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + k), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addQuadCurve(to: CGPoint(x: r.maxX - k, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - k), control: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: tip, control: CGPoint(x: r.minX - 13, y: r.maxY + 2))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - k - 17), control: CGPoint(x: r.minX - 18, y: r.maxY - 12))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
        p.addQuadCurve(to: CGPoint(x: r.minX + k, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

private struct Answer: View {
    @ObservedObject var guide: Guide
    var blank: StoryTemplate.Blank
    var body: some View {
        TextField(
            blank.ask,
            text: Binding(
                get: { guide.plan.answers[blank.id] ?? "" },
                set: { s in guide.change("Change Answer", merge: "answer-\(blank.id)") { _, p in p.answers[blank.id] = s.isEmpty ? nil : s }
                }), prompt: Text(blank.example)
        )
        .labelsHidden().textFieldStyle(.roundedBorder)
    }
}

// MARK: Who helps

/// Who writes, and draws if that is wanted: Suddenly’s own AI, somebody’s key, or their agent.
private struct HelperMenu: View {
    @ObservedObject var guide: Guide
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared
    var body: some View {
        Menu("By \(guide.agent?.name ?? ai.byline(of: ai.maker))") {
            ForEach(Maker.allCases.filter(ai.isReady), id: \.self) { m in
                Button(ai.name(of: m)) {
                    guide.handover = ""
                    ai.maker = m
                }
            }
            if !guide.agents.isEmpty {
                Divider()
                ForEach(guide.agents) { a in Button(a.name) { guide.handover = a.rawValue } }
            }
            Divider()
            SetupChoices()
        }.fixedSize()
    }
}

/// The ways to get somebody to help.
struct SetupChoices: View {
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared
    var body: some View {
        if !ai.isReady(.account), account.connection == nil { Button("Suddenly’s AI, with a Free Account…") { SettingsWindow.show(.web) } }
        Button("Claude, Codex or Another Agent…") { SettingsWindow.show(.agents) }
        if !ai.isReady(.key) { Button("Your Own OpenRouter Key…") { SettingsWindow.show(.ai) } }
    }
}

// MARK: 5. Who makes the pictures

struct PicturesStep: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading("Who makes the pictures?")
            VStack(alignment: .leading, spacing: 10) {
                WayRow(
                    on: guide.best == .cast, name: guide.hasPhotos ? "The photos you added" : "Our actors",
                    line: guide.hasPhotos
                        ? "Everybody is cut out, inked and put in a drawn place. Free, and made on this Mac."
                        : "Drawn already, and they know the script. Free, and made on this Mac."
                ) { guide.way = .cast }
                WayRow(
                    on: guide.best == .drawn,
                    name: ai.canGenerate && ai.maker == .key ? "An image model draws them" : "Suddenly’s AI draws them", line: drawing
                ) {
                    guide.way = .drawn
                    guide.handover = ""
                } more: {
                    if !ai.canGenerate { PictureSetup() } else if Maker.allCases.filter(ai.isReady).count > 1 { MakerMenu().labelsHidden() }
                }
                WayRow(
                    on: guide.best == .agent, name: guide.agent.map { "\($0.name) draws them" } ?? "Claude or another agent draws them",
                    line: handing
                ) {
                    guide.way = .agent
                    guide.callAgent()
                } more: {
                    AgentChoice(guide: guide)
                }
                WayRow(
                    on: guide.best == .own, name: "I’ll add my own",
                    line: guide.mine.isEmpty
                        ? "Every panel gets a note of what goes in it. Drop pictures here, or on the pages later."
                            + (guide.getsCovers ? " For a cover, choose Page > Add Cover once they are in." : "")
                        : "\(guide.mine.count) picture\(guide.mine.count == 1 ? "" : "s") to go in, in this order. The rest of the panels get a note."
                ) {
                    guide.way = .own
                } more: {
                    HStack {
                        Button("Choose Pictures…") {
                            guide.mine += PictureSource.choose("Choose pictures for the panels, in the order of the story.", folders: true)
                        }
                        if !guide.mine.isEmpty { Button("Remove Them") { guide.mine = [] } }
                    }
                }
            }
            Spacer(minLength: 0)
            if guide.isUnwritten { unwritten }
        }
    }

    /// What it costs to have them drawn, before anybody presses anything.
    private var drawing: String {
        let like =
            guide.hasPhotos
            ? "New pictures of the people in your photos, which are sent along."
            : "New pictures for every panel, with the same people in all of them."
        guard ai.canGenerate else { return like }
        return "\(like) \(ai.price(pictures: guide.pictures, cast: guide.drawsCast))"
    }

    private var handing: String {
        guard let a = guide.agent ?? guide.agents.first else { return "It draws in a comic that opens here, and you watch." }
        return
            (guide.opens(a)
            ? "It opens with your request written out. You send it, then watch the comic fill in here."
            : "Your request is copied for you to paste. Then watch the comic fill in here.")
            + (guide.hasPhotos ? " It gets to see your photos." : "")
    }

    private var unwritten: some View {
        let byAI = ai.canGenerate || guide.agent != nil
        return VStack(alignment: .leading, spacing: 3) {
            Text(byAI ? "Your idea gets written first" : "Your idea isn’t a script yet").fontWeight(.semibold)
            if byAI { Text("“\(guide.plan.idea)”").foregroundStyle(.secondary).lineLimit(2) }
            Text(
                byAI
                    ? "It takes the place of the script there is now."
                    : "Nobody is set up to write it, so the comic is made from the script in step 4."
            ).foregroundStyle(.secondary)
        }
        .padding(.bottom, 4)
    }
}

/// Which agent it is, when there are several, or the way to the first one.
struct AgentChoice: View {
    @ObservedObject var guide: Guide
    var body: some View {
        if guide.agents.isEmpty {
            Button("Connect an Agent…") { SettingsWindow.show(.agents) }
        } else if guide.agents.count > 1 {
            Picker("Agent", selection: Binding(get: { guide.agent?.rawValue ?? "" }, set: { guide.handover = $0 })) {
                ForEach(guide.agents) { Text($0.name).tag($0.rawValue) }
            }.labelsHidden().fixedSize()
        }
    }
}

/// What it takes before a model can do anything.
struct PictureSetup: View {
    @ObservedObject private var account = Account.shared
    var body: some View {
        if account.me?.drawing == false {
            Text("Your account is connected, but its server has no AI set up yet.").font(.callout)
        } else {
            ConnectView(label: "Connect a Free Account…")
            if account.pairing == nil { Button("Use my own OpenRouter key") { SettingsWindow.show(.ai) }.buttonStyle(.link) }
        }
    }
}

/// One of the ways to get pictures. There is more to it once it is chosen.
struct WayRow<More: View>: View {
    var on: Bool, name: String, line: String, action: () -> Void
    @ViewBuilder var more: More

    init(on: Bool, name: String, line: String, action: @escaping () -> Void, @ViewBuilder more: () -> More = { EmptyView() }) {
        self.on = on
        self.name = name
        self.line = line
        self.action = action
        self.more = more()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 14, weight: .semibold))
                    Text(line).foregroundStyle(on ? Color(cgColor: Ink.black.cgColor).opacity(0.78) : .secondary).multilineTextAlignment(
                        .leading
                    ).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            if on { more }
        }
        .padding(.horizontal, 14).padding(.vertical, 11).modifier(Taken(on: on))
    }
}

/// Yellow when it is the one that is taken, and a thin line around it when it isn’t.
struct Taken: ViewModifier {
    var on: Bool
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let ink = Color(cgColor: Ink.black.cgColor)
        content
            .foregroundStyle(on ? ink : .primary).environment(\.colorScheme, on ? .light : scheme)
            .background(on ? Color(cgColor: Ink.yellow.cgColor) : .primary.opacity(hover ? 0.05 : 0.001))
            .overlay(
                Rectangle().strokeBorder(on ? ink : .rule.opacity(hover ? 0.7 : 0.4), lineWidth: on ? 2.4 : 1.4).allowsHitTesting(false)
            )
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}
