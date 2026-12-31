import AppKit
import ComicCore
import SwiftUI
import UniformTypeIdentifiers

/// The window everything starts from.
@MainActor
enum Welcome {
    private(set) static var window: NSWindow?
    private static let keeper = Keeper()

    static func show() {
        if window == nil {
            let size = NSSize(width: 1000, height: Stagehand.size.height)
            let w = NSWindow(
                contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered,
                defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = "Welcome to Suddenly"
            w.isReleasedWhenClosed = false
            w.isRestorable = false
            w.delegate = keeper
            let host = NSHostingView(rootView: GuideView())
            host.safeAreaRegions = []
            host.sizingOptions = []
            w.contentView = host
            w.setContentSize(size)
            for b in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { w.standardWindowButton(b)?.isHidden = true }
            w.center()
            window = w
        }
        Guide.shared.look()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    static func close() { window?.orderOut(nil) }
    /// Whatever is being typed is taken as it stands.
    static func stopTyping() { window?.makeFirstResponder(nil) }

    static func blank(_ size: PageSize) {
        var comic = Comic(size: size)
        let t =
            LayoutTemplate.suited(to: size).first { $0.name == "Classic" || $0.name == "Gag strip" } ?? LayoutTemplate.suited(to: size)[0]
        comic.pages = [Page(root: t.make(size: comic.frame.size, gutter: comic.style.gutter))]
        ComicDocument.open(comic, store: AssetStore()).editor.given = comic.pages[0].root
        close()
    }

    static func start(with pictures: [PictureSource], size: PageSize = .comicBook) {
        let d = ComicDocument.open(Comic(size: size), store: AssetStore())
        close()
        d.editor.importPictures(pictures) { ids in
            d.editor.place(ids)
            d.editor.undo?.removeAllActions()
        }
    }

    static func openSample() {
        let (comic, store) = SampleComic.make()
        _ = ComicDocument.open(comic, store: store)
        close()
    }
}

/// Everything in the window has one history, the plan’s.
private final class Keeper: NSObject, NSWindowDelegate {
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { Guide.shared.editor.undo }
    func windowWillReturnFieldEditor(_ w: NSWindow, to client: Any?) -> Any? { QuietEditor.standing(in: w, for: client) }
}

/// Types into text fields without keeping a history of its own. What is typed is part of the comic, which has one,
/// and with two of them Undo would take the same words back twice.
final class QuietEditor: NSTextView {
    override var allowsUndo: Bool {
        get { false }
        set {}
    }
    private static var all = NSMapTable<NSWindow, QuietEditor>.weakToStrongObjects()

    static func standing(in w: NSWindow, for client: Any?) -> QuietEditor? {
        guard let field = client as? NSTextField, !(field is NSSecureTextField), !(field is NSSearchField) else { return nil }
        if let e = all.object(forKey: w) { return e }
        let e = QuietEditor(frame: .zero)
        e.isFieldEditor = true
        all.setObject(e, forKey: w)
        return e
    }
}

extension PictureSource {
    /// Takes in whatever was dropped, in the order it came.
    @MainActor static func read(_ items: [NSItemProvider], then: @escaping @MainActor ([PictureSource]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var found: [Int: [PictureSource]] = [:]
        for (i, item) in items.enumerated() {
            group.enter()
            if item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = item.loadObject(ofClass: URL.self) { u, _ in
                    DispatchQueue.main.async {
                        let all = u.map { u in MainActor.assumeIsolated { CanvasView.expand(u).map(PictureSource.file) } }
                        lock.withLock { found[i] = all }
                        group.leave()
                    }
                }
            } else {
                item.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in
                    lock.withLock { found[i] = d.map { [.data($0)] } }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { then(found.sorted { $0.key < $1.key }.flatMap(\.value)) } }
    }

    /// Asks for files.
    @MainActor static func choose(_ message: String, folders: Bool = false, several: Bool = true) -> [PictureSource] {
        let p = NSOpenPanel()
        p.allowedContentTypes = folders ? [.image, .folder] : [.image]
        p.allowsMultipleSelection = several
        p.canChooseDirectories = folders
        p.message = message
        return p.runModal() == .OK ? p.urls.flatMap(CanvasView.expand).map { .file($0) } : []
    }
}

// MARK: The window

/// The comic as it is getting on, beside the step it is at.
struct GuideView: View {
    @ObservedObject private var guide = Guide.shared
    var body: some View {
        GuideWindow(guide: guide, editor: guide.editor, casting: guide.casting).id(ObjectIdentifier(guide.editor))
            #if DEBUG
        // Nothing moves while the display is asleep, and a run-through doesn’t wait for it.
        .transaction {
            if Rehearsal.isOn {
                $0.animation = nil
                $0.disablesAnimations = true
            }
        }
            #endif
    }
}

private struct GuideWindow: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    @ObservedObject var casting: Casting
    @ObservedObject private var ai = AI.shared
    @ObservedObject private var account = Account.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var isOver = false

    var body: some View {
        HStack(spacing: 0) {
            StageView(guide: guide, editor: editor)
            VStack(alignment: .leading, spacing: 0) {
                Strip(guide: guide, editor: editor).padding(.top, 38).padding(.bottom, 22)
                ZStack(alignment: .topLeading) { step.id(guide.step).transition(turn) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipShape(Rectangle().inset(by: -14))
                bar.frame(height: 60)
            }
            .padding(.horizontal, 28)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 1000, height: Stagehand.size.height)
        .ignoresSafeArea()
        .animation(.easeOut(duration: still ? 0.12 : 0.24), value: guide.step)
        .overlay { if isOver { Rectangle().strokeBorder(Color(nsColor: .pencil), lineWidth: 5).allowsHitTesting(false) } }
        .onDrop(of: [.fileURL, .image], isTargeted: $isOver) { drop($0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in guide.look() }
        .onReceive(NotificationCenter.default.publisher(for: .agentsChanged)) { _ in guide.look() }
    }

    @ViewBuilder private var step: some View {
        switch guide.step {
        case .story: StoryStep(guide: guide)
        case .cast: CastStep(editor: editor, casting: casting)
        case .look: LookStep(guide: guide, editor: editor)
        case .script: ScriptStep(guide: guide, editor: editor)
        case .pictures: PicturesStep(guide: guide, editor: editor)
        }
    }

    /// Steps go by like pages, in the direction somebody is reading.
    private var turn: AnyTransition {
        guard !still else { return .opacity }
        let far: CGFloat = guide.isForward ? 36 : -36
        return .asymmetric(insertion: .offset(x: far).combined(with: .opacity), removal: .offset(x: -far).combined(with: .opacity))
    }

    private var bar: some View {
        HStack(spacing: 10) {
            if guide.step == .story {
                OtherWays(sample: !guide.plan.isChosen)
            } else {
                Button {
                    guide.back()
                } label: {
                    Label("Back", systemImage: "chevron.left").padding(.vertical, 6).contentShape(Rectangle())
                }.keyboardShortcut("[", modifiers: .command)
                Button {
                    guide.startOver()
                } label: {
                    Text("Start Over").padding(.vertical, 6).contentShape(Rectangle())
                }.padding(.leading, 6).help("Forget this one and begin again")
            }
            Spacer(minLength: 0)
            if let n = editor.notice {
                Text(n).font(.callout).multilineTextAlignment(.trailing).lineLimit(3).foregroundStyle(.primary).transition(.opacity)
            }
            if guide.step != .story || guide.plan.isChosen { onward }
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
    }

    private var onward: some View {
        Button {
            guide.step == .pictures ? guide.make() : guide.next()
        } label: {
            HStack(spacing: 7) {
                if guide.isMaking { ProgressView().controlSize(.small) }
                Text(label)
            }
        }
        .buttonStyle(Onward())
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(guide.isMaking || editor.work != nil || !canGoOn)
    }

    private var label: String {
        guard guide.step == .pictures else { return "Next" }
        guard guide.best == .agent, let a = guide.agent else {
            return guide.isMaking ? "Making It" : guide.isStorybook ? "Make the Storybook" : "Make the Comic"
        }
        return guide.opens(a) ? "Open \(a.name)" : "Copy the Request"
    }

    private var canGoOn: Bool {
        guard guide.step == .pictures else { return true }
        return switch guide.best {
        case .drawn: ai.canGenerate
        case .agent: guide.agent != nil
        case .cast, .own: true
        }
    }

    /// Pictures mean something else at every step: a comic made of them, the cast, or what goes in the panels.
    private func drop(_ items: [NSItemProvider]) -> Bool {
        PictureSource.read(items) { all in
            if case .file(let u)? = all.first, u.pathExtension == ComicPackage.fileExtension {
                NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { _, _, _ in Welcome.close() }
                return
            }
            guard !all.isEmpty else { return }
            switch guide.step {
            case .story: Welcome.start(with: all)
            case .cast, .look, .script: casting.take(all)
            case .pictures:
                guide.way = .own
                guide.mine += all
            }
        }
        return true
    }
}

/// The way on, a panel cut the way those above are.
private struct Onward: ButtonStyle {
    @Environment(\.isEnabled) private var isOn
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        let shape = Slant(first: false, last: false)
        let yellow = Color(cgColor: Ink.yellow.cgColor)
        let black = Color(cgColor: Ink.black.cgColor)
        c.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(hover && isOn ? black : Color(nsColor: .windowBackgroundColor))
            .padding(.horizontal, 24).frame(height: 34)
            .background(shape.fill(hover && isOn ? yellow : .rule)).overlay(
                shape.stroke(hover && isOn ? black : .rule, style: StrokeStyle(lineWidth: 2, lineJoin: .miter))
            )
            .contentShape(shape).offset(x: c.isPressed ? 1 : 0, y: c.isPressed ? 1 : 0).opacity(isOn ? 1 : 0.35)
            .onHover { hover = $0 }
    }
}

/// The five steps as the panels of a strip. Once there is a story, any of them can be opened.
private struct Strip: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor

    var body: some View {
        HStack(spacing: -4) {
            ForEach(Guide.Step.allCases, id: \.self) { s in
                let on = s == guide.step
                let shape = Slant(first: s == .story, last: s == .pictures)
                Button {
                    guide.go(s)
                } label: {
                    HStack(spacing: 6) {
                        Text("\(s.rawValue + 1)").opacity(on ? 1 : 0.55)
                        Text(s.name.uppercased())
                    }
                    .font(.custom(LetteringFonts.defaultFamily, size: 13).weight(.bold))
                    .foregroundStyle(on ? Color(cgColor: Ink.black.cgColor) : guide.canOpen(s) ? .primary : .secondary)
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(shape.fill(on ? Color(cgColor: Ink.yellow.cgColor) : .primary.opacity(0.001)))
                    .overlay(
                        shape.stroke(
                            on ? Color(cgColor: Ink.black.cgColor) : .rule.opacity(guide.canOpen(s) ? 0.75 : 0.28),
                            style: StrokeStyle(lineWidth: on ? 2.4 : 1.6, lineJoin: .miter))
                    )
                    .contentShape(shape)
                }
                .buttonStyle(.plain).disabled(!guide.canOpen(s)).zIndex(on ? 1 : 0)
                .accessibilityLabel("Step \(s.rawValue + 1), \(s.name)").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A panel cut at a slant, the way a page of action is.
private struct Slant: Shape {
    var first: Bool, last: Bool
    func path(in r: CGRect) -> Path {
        let k: CGFloat = 9
        var p = Path()
        p.move(to: CGPoint(x: r.minX + (first ? 0 : k), y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - (last ? 0 : k), y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Ways to a comic that need no planning.
private struct OtherWays: View {
    var sample: Bool
    var body: some View {
        Group {
            Menu("Open") {
                ForEach(NSDocumentController.shared.recentDocumentURLs.prefix(8), id: \.self) { u in
                    Button(u.deletingPathExtension().lastPathComponent) {
                        NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { d, _, e in
                            if d != nil { Welcome.close() } else if let e { NSApp.presentError(e) }
                        }
                    }
                }
                if !NSDocumentController.shared.recentDocumentURLs.isEmpty { Divider() }
                Button("Other…") { NSDocumentController.shared.openDocument(nil) }
            }
            Menu("Blank Pages") { ForEach(PageSize.all, id: \.self) { s in Button(s.name) { Welcome.blank(s) } } }
            Button("From Pictures…") {
                let all = PictureSource.choose("Choose the pictures for your comic, or a folder of them.", folders: true)
                if !all.isEmpty { Welcome.start(with: all) }
            }
            .help("Lays them out to fit, then inks them. You can also drop them on this window.")
            if sample { Button("The Sample") { Welcome.openSample() }.help("A finished two-page story to take apart") }
        }
        .menuStyle(.button).buttonStyle(.bordered).foregroundStyle(.primary).fixedSize()
    }
}

/// What it is going to be, as far as anybody can tell by now.
private struct StageView: View {
    @ObservedObject var guide: Guide
    @ObservedObject var editor: Editor
    @State private var shown: CGImage?
    @State private var turn = 0

    var body: some View {
        let scene = guide.scene
        ZStack {
            Color(cgColor: Ink.yellow.cgColor)
            if let shown { Image(decorative: shown, scale: 2).id(turn).transition(.opacity) }
            Grip()
        }
        .frame(width: Stagehand.size.width, height: Stagehand.size.height).clipped()
        .overlay(alignment: .bottom) { if case .page = scene, pages > 1 { turner.padding(.bottom, 15) } }
        .accessibilityElement(children: .contain).accessibilityLabel(what(scene))
        .task(id: scene) {
            // Typing goes faster than drawing.
            if shown != nil { try? await Task.sleep(for: .milliseconds(90)) }
            guard !Task.isCancelled, let new = await guide.stagehand.picture(scene, editor.store), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                shown = new
                turn += 1
            }
            guide.onStage = scene
        }
    }

    private var pages: Int { Script(parsing: editor.comic.script).pages.count }

    private var turner: some View {
        let count = max(1, pages)
        let now = min(guide.page, count - 1)
        let ink = Color(cgColor: Ink.black.cgColor)
        return HStack(spacing: 2) {
            Button {
                guide.page = now - 1
            } label: {
                Image(systemName: "chevron.left").frame(width: 26, height: 24).contentShape(Rectangle())
            }.disabled(now == 0).opacity(now == 0 ? 0.3 : 1).accessibilityLabel("Previous page")
            Text("Page \(now + 1) of \(count)").font(.custom(LetteringFonts.defaultFamily, size: 13).weight(.bold)).monospacedDigit()
            Button {
                guide.page = now + 1
            } label: {
                Image(systemName: "chevron.right").frame(width: 26, height: 24).contentShape(Rectangle())
            }.disabled(now == count - 1).opacity(now == count - 1 ? 0.3 : 1).accessibilityLabel("Next page")
        }
        .buttonStyle(.plain).foregroundStyle(ink).font(.system(size: 11, weight: .bold)).padding(.horizontal, 3)
        .background(.white).overlay(Rectangle().strokeBorder(ink, lineWidth: 2))
    }

    private func what(_ s: Guide.Scene) -> String {
        switch s {
        case .splash: "Suddenly, it’s a comic."
        case .poster(let t): "A poster for “\(t.name)”"
        case .cover(let c, _, _): "The cover: \(c.cast.map(\.name.asName).formatted()) in “\(c.title)”"
        case .page(let c, _, _, _, _): "Pages of “\(c.title)”"
        }
    }
}

/// The window is moved by the picture in it. Everything beside that has somewhere of its own to go when it is dragged.
private struct Grip: NSViewRepresentable {
    final class Handle: NSView { override func mouseDown(with e: NSEvent) { window?.performDrag(with: e) } }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ v: Handle, context: Context) {}
}

extension Color {
    /// Ink on paper, chalk at night.
    static let rule = Color(
        nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.82) : NSColor(cgColor: Ink.black.cgColor)!
        })
}
