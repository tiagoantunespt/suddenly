import AppKit
import ComicCore
import SwiftUI

@MainActor
final class AI: ObservableObject {
    static let shared = AI()
    @Published var routerKey = "" {
        didSet {
            if ready, oldValue != routerKey {
                saved = Keychain.write("openrouter", routerKey.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }
    @Published var jevKey = "" {
        didSet {
            if ready, oldValue != jevKey { saved = Keychain.write("typesafe", jevKey.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
    }
    @Published var saved = true
    @AppStorage("textModel") var textModel = OpenRouter.textModels[0]
    @AppStorage("imageModel") var imageModel = OpenRouter.imageModels[0]
    @AppStorage("server") var server = OpenRouter.standard.absoluteString
    /// Who writes and draws, once somebody has chosen.
    @AppStorage("maker") var picked: Maker?
    private var ready = false

    private init() {
        #if DEBUG
        // Rehearsals talk to a stand-in server and never touch the keychain. With an empty address they have no keys at all.
        if let s = ProcessInfo.processInfo.environment["SUDDENLY_FAKE_AI"] {
            if s.isEmpty { return }
            fake = URL(string: s)
            routerKey = "test"
            jevKey = "test"
            return
        }
        #endif
        routerKey = Keychain.read("openrouter")
        jevKey = Keychain.read("typesafe")
        ready = true
    }
    private var fake: URL?

    var base: URL {
        fake?.appendingPathComponent("api/v1") ?? URL(string: server.trimmingCharacters(in: .whitespaces)) ?? OpenRouter.standard
    }
    var canGenerate: Bool { isReady(maker) }
    var router: OpenRouter { maker == .account ? Account.shared.connection?.cloud.ai ?? own : own }
    private var own: OpenRouter {
        OpenRouter(key: routerKey.trimmingCharacters(in: .whitespacesAndNewlines), base: base, textModel: textModel, imageModel: imageModel)
    }
    var director: Director? {
        jevKey.isEmpty ? nil : Director(key: jevKey.trimmingCharacters(in: .whitespacesAndNewlines), base: fake ?? Director.standard)
    }
}

// MARK: What the editor can ask for

extension Editor {
    func write(_ brief: Writer.Brief) {
        let writer = Writer(AI.shared.router)
        run("Writing") { [self] _ in
            let (script, cast) = try await writer.write(brief)
            try Task.checkCancellation()
            // Pages that already have pictures on them are left alone; everything else is laid out from the script.
            change("Write Script") { c in
                c.script = script.text
                c.recast(cast)
                c.fillParts()
                if !script.title.isEmpty, c.title == "Untitled" || c.title.isEmpty { c.title = script.title }
                if c.story.allSatisfy({ c.pages[$0].isEmpty }) {
                    c.pages = script.pages.map { PageBuilder.page(for: $0, comic: c) } + c.pages.filter { $0.role != nil }
                    c.bind()
                }
                for i in c.pages.indices {
                    if let words = c.written(i, in: script) { c.pages[i] = AutoLetterer(c, store: store).letter(c.pages[i], with: words) }
                }
            }
            pageIndex = comic.story.first ?? 0
            say("“\(script.title.isEmpty ? "Your comic" : script.title)” is written. Change anything you like in the Script tab.")
        }
    }

    /// The panels a drawing request would cover, with what is said in them.
    func drawPlan(_ scope: DrawScope) -> [Studio.Job] {
        let chosen = Set(selectedPanels.map(\.id))
        let now = pageIndex
        let comic = comic
        return comic.jobs { i, p in
            switch scope {
            case .selected: i == now && chosen.contains(p.id)
            case .pageEmpty: i == now && comic.pages[i].isEmpty(p.panel)
            case .allEmpty: comic.pages[i].isEmpty(p.panel)
            }
        }
    }

    enum DrawScope: Hashable { case selected, pageEmpty, allEmpty }

    func draw(_ scope: DrawScope, style: Illustrator.Style, reletter: Bool) {
        let plan = drawPlan(scope)
        guard !plan.isEmpty else {
            say("Those panels need a description first.")
            return
        }
        run("Drawing") { [self] report in
            say(
                try await draw(
                    plan, style: style, reletter: reletter, step: "Draw Panels", merge: "drag-draw-\(UUID().uuidString)", report: report))
        }
    }

    /// Draws panels one by one, each showing up as soon as it is done. Returns what to tell about it.
    func draw(_ plan: [Studio.Job], style: Illustrator.Style, reletter: Bool, step: String, merge: String, report: (Double?) -> Void)
        async throws -> String
    {
        var studio = Studio(AI.shared.router, director: AI.shared.director, style: style, going: comic, store)
        var drawn = 0
        var end = ""
        let what = comic.style.isBookish ? "picture" : "panel"
        defer { Account.shared.refresh() }
        do {
            if comic.wantsSheet(in: style, for: plan.count) {
                doing("Drawing the cast")
                report(nil)
                do {
                    let sheet = try await studio.drawSheet(comic, store)
                    change(step, merge: merge) { $0.sheet = sheet }
                } catch AIFailure.refused { /* They can still be drawn from their photos, a panel at a time. */  }
            }
            for (n, job) in plan.enumerated() {
                doing("Drawing \(what) \(n + 1) of \(plan.count)")
                report(Double(n) / Double(plan.count))
                glance(at: job.page)
                guard let id = try await studio.draw(job, of: comic, store) else { continue }
                try Task.checkCancellation()
                drawn += 1
                change(step, merge: merge) { c in
                    c.hang(id, job, in: style, store: store)
                    // The words move to suit the new art, except where somebody has already seen to them.
                    if reletter { c.reletter(job.page, c.scripted(job.page).filter { $0.key == job.panel }, store: store) }
                }
            }
        } catch {
            if drawn == 0 { throw error }
            end = "Stopped after \(drawn) of \(plan.count)" + (error is CancellationError ? "." : ": \(error.localizedDescription)")
            Account.shared.explain(error, over: window)
        }
        let script = Script(parsing: comic.script)
        let bare = Set(plan.map(\.page)).filter { i in
            comic.written(i, in: script) != nil && comic.pages[i].elements.allSatisfy { if case .sticker = $0 { true } else { false } }
        }
        if reletter, script.lineCount > 0, !bare.isEmpty {
            change(step, merge: merge) { c in
                for i in bare {
                    if let words = c.written(i, in: script) { c.pages[i] = AutoLetterer(c, store: store).letter(c.pages[i], with: words) }
                }
            }
        }
        // A comic is read from the start. After a look at the last picture, that is.
        if let first = plan.map(\.page).min(), first != pageIndex {
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                glance(at: first)
            }
        }
        return end.isEmpty
            ? "Drew \(drawn) \(what)\(drawn == 1 ? "" : "s")"
                + (studio.cost > 0 && AI.shared.maker == .key ? String(format: " for $%.2f.", studio.cost) : ".") : end
    }

    /// Has the cast drawn on their own once more, for whoever isn’t happy with how they came out. What is drawn later goes by it.
    func drawCast() {
        guard let old = comic.sheet else { return }
        run("Drawing the cast") { [self] _ in
            defer { Account.shared.refresh() }
            var studio = Studio(AI.shared.router, style: old.style, going: comic, store)
            do {
                let sheet = try await studio.drawSheet(comic, store)
                change("Draw Cast") { $0.sheet = sheet }
            } catch {
                Account.shared.explain(error, over: window)
                throw error
            }
        }
    }

    /// Lets Jev decide which picture shows which panel of the script.
    func matchPictures() {
        guard let director = AI.shared.director else {
            say("Matching pictures needs a TypeSafe key. Add one in Settings.")
            return
        }
        let script = Script(parsing: comic.script)
        let placed = page.root.panels.compactMap(\.picture)
        guard let written = comic.written(pageIndex, in: script), placed.count > 1 else {
            say("This page needs a script and at least two pictures.")
            return
        }
        let i = pageIndex
        let wanted = written.panels.map { p in
            p.description
                + (p.lines.isEmpty
                    ? "" : " " + p.lines.map { $0.speaker.isEmpty ? $0.text : "\($0.speaker) says: \($0.text)" }.joined(separator: " "))
        }
        let small = placed.compactMap { store.image($0.asset).flatMap { Illustrator.reference($0, longest: 512) } }
        run("Matching pictures to the script") { [self] _ in
            let match = try await director.match(small, to: wanted)
            change("Match Pictures") { c in
                for (k, p) in c.layout(c.pages[i]).panels.enumerated() where match.indices.contains(k) {
                    c.pages[i].root.updatePanel(p.id) {
                        $0.picture = match[k].map { SmartLayout.framed(placed[$0].asset, in: p, store: store) } ?? $0.picture
                    }
                }
                c.pages[i] = AutoLetterer(c, store: store).letter(c.pages[i], with: written)
            }
        }
    }
}

// MARK: The sheet

@MainActor
enum AssistantPanel {
    static func show(for editor: Editor, over window: NSWindow) {
        editor.typing = nil
        let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        let close = { [weak window, weak sheet] in if let sheet { window?.endSheet(sheet) } }
        sheet.contentView = NSHostingView(
            rootView: AssistantView(editor: editor, close: close) { [weak window] in
                close()
                (window?.windowController as? ComicWindowController)?.showCast(nil)
            })
        window.beginSheet(sheet)
    }
}

struct AssistantView: View {
    @ObservedObject var editor: Editor
    var close: () -> Void
    /// Closes this and shows who is in the comic.
    var showCast: () -> Void
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared
    @State private var mode = Mode.write
    @State private var idea = ""
    @State private var pages = 2
    @State private var panels = 5
    @State private var tone = "Funny"
    @State private var rework = false
    @State private var scope = Editor.DrawScope.pageEmpty
    @AppStorage("drawStyle") private var usual = Illustrator.Style.clear
    @State private var reletter = true
    @State private var key = ""
    @FocusState private var focus: Bool

    enum Mode { case write, draw }

    private var styles: [Illustrator.Style] { editor.comic.style.isBookish ? Scout.styles : Illustrator.Style.comic }
    /// The one picked last, for one comic or another. A book goes on in the one it was begun in, since others have other styles to pick from.
    private var style: Illustrator.Style {
        if let begun = editor.comic.drawnIn, editor.comic.style.isBookish, picked == nil { return begun }
        return styles.contains(usual) ? usual : styles[0]
    }
    @State private var picked: Illustrator.Style?

    init(editor: Editor, close: @escaping () -> Void, showCast: @escaping () -> Void) {
        self.editor = editor
        self.close = close
        self.showCast = showCast
        let script = Script(parsing: editor.comic.script)
        // Open on whatever is the likely next step.
        _mode = State(
            initialValue: !editor.selectedPanels.isEmpty || (!script.pages.isEmpty && !editor.drawPlan(.allEmpty).isEmpty) ? .draw : .write)
        _scope = State(initialValue: !editor.drawPlan(.selected).isEmpty ? .selected : .pageEmpty)
        _idea = State(initialValue: "")
        // A storybook has one picture to a page, and more of those.
        if editor.comic.style.storybook != nil {
            _pages = State(initialValue: 8)
            _panels = State(initialValue: 1)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("", selection: $mode) {
                Text("Write").tag(Mode.write)
                Text("Draw").tag(Mode.draw)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 200).frame(maxWidth: .infinity)
            if !ai.canGenerate { MakerSetup(key: $key) } else if mode == .write { write } else { draw }
            HStack {
                if ai.canGenerate, ai.maker == .key {
                    Text("Uses \(mode == .write ? ai.textModel : ai.imageModel)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                if ai.canGenerate {
                    Button(mode == .write ? (rework ? "Rework Script" : "Write Comic") : drawLabel, action: go).keyboardShortcut(
                        .defaultAction
                    ).disabled(!canGo)
                }
            }
        }
        .padding(22).frame(width: 500)
        .onAppear {
            focus = true
            account.refresh()
        }
    }

    private var plan: [Studio.Job] { editor.drawPlan(scope) }
    private var drawLabel: String { plan.isEmpty ? "Draw" : plan.count == 1 ? "Draw 1 Panel" : "Draw \(plan.count) Panels" }
    private var canGo: Bool {
        mode == .draw ? !plan.isEmpty : rework || !idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func go() {
        close()
        if mode == .write {
            editor.write(
                .init(
                    idea: idea, pages: pages, panels: panels, tone: tone, draft: rework ? editor.comic.script : nil,
                    cast: editor.comic.cast,
                    storybook: editor.comic.style.storybook != nil))
        } else {
            editor.draw(scope, style: style, reletter: reletter)
        }
    }

    private var write: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(rework ? "What should change?" : "What is it about?").font(.headline)
                TextField(
                    rework
                        ? "Give the robot more to do. End on the cat."
                        : "A lighthouse cat meets the new keeper, who is a robot and has never seen a fish.", text: $idea, axis: .vertical
                ).lineLimit(4...8).textFieldStyle(.roundedBorder).focused($focus)
            }
            Form {
                Picker("Tone", selection: $tone) { ForEach(Writer.tones, id: \.self) { Text($0) } }.fixedSize()
                Stepper("Pages: \(pages)", value: $pages, in: 1...12)
                if panels == 1 {
                    Stepper("Panels on each: 1", value: $panels, in: 1...9)
                } else {
                    Stepper("Panels on each: about \(panels)", value: $panels, in: (editor.comic.style.storybook == nil ? 2 : 1)...9)
                }
                MakerMenu()
                if !editor.comic.script.isEmpty { Toggle("Rework the script I have", isOn: $rework) }
            }
            people(editor.comic.cast.isEmpty ? "Whoever turns up in the story becomes the cast." : "They are the ones the story is about.")
            if !editor.comic.script.isEmpty {
                Text("This replaces the script and its balloons. You can undo it.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var draw: some View {
        VStack(alignment: .leading, spacing: 14) {
            Form {
                Picker("Panels", selection: $scope) {
                    if !editor.selectedPanels.isEmpty {
                        Text(editor.selectedPanels.count == 1 ? "The selected panel" : "The \(editor.selectedPanels.count) selected panels")
                            .tag(Editor.DrawScope.selected)
                    }
                    Text("Empty panels on this page").tag(Editor.DrawScope.pageEmpty)
                    Text("All empty panels").tag(Editor.DrawScope.allEmpty)
                }.fixedSize()
                Picker(
                    "Style",
                    selection: Binding(
                        get: { style },
                        set: {
                            usual = $0
                            picked = $0
                        })
                ) { ForEach(styles, id: \.self) { Text($0.name).tag($0) } }.fixedSize()
                if !editor.comic.script.isEmpty { Toggle("Move the balloons to suit the new art", isOn: $reletter) }
                MakerMenu()
            }
            if plan.isEmpty {
                Text("Nothing to draw yet. Give a panel a description under What Happens Here, or write a script.").foregroundStyle(
                    .secondary
                ).fixedSize(horizontal: false, vertical: true)
            } else {
                let sheet = editor.comic.wantsSheet(in: style, for: plan.count)
                Text(ai.price(pictures: plan.count + (sheet ? 1 : 0), cast: sheet)).font(.callout).foregroundStyle(.secondary).fixedSize(
                    horizontal: false, vertical: true)
            }
            people(
                editor.comic.cast.contains { !$0.photos.isEmpty }
                    ? "Their photos are sent along, so everybody can be recognized."
                    : "Add photos or describe them, and they look the same in every panel.")
        }
    }

    /// Who it is about, and the way to change that.
    private func people(_ line: String) -> some View {
        var c = editor.comic
        c.fillParts()
        return HStack(spacing: 10) {
            HStack(spacing: -7) {
                ForEach(Array(c.cast.prefix(6).enumerated()), id: \.element.name) { i, m in
                    Portrait(member: m, style: c.style, card: i, size: CGSize(width: 38, height: 38), store: editor.store).overlay(
                        Rectangle().strokeBorder(Color(cgColor: Ink.black.cgColor), lineWidth: 1.6)
                    ).help(m.name.asName)
                }
            }
            Text(line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(c.cast.isEmpty ? "Add Somebody…" : "Change Cast…", action: showCast).fixedSize()
        }
    }
}
