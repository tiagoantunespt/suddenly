import AppKit
import ComicCore
import SwiftUI

/// Puts a comic on the person’s shelf on the web.
@MainActor
enum PublishPanel {
    static func show(for document: ComicDocument, over window: NSWindow) {
        guard window.attachedSheet == nil else { return }
        document.editor.typing = nil
        let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        let work = Publishing(document)
        let host = NSHostingController(
            rootView: PublishView(work: work, editor: document.editor) { [weak window, weak sheet] in
                work.stop()
                if let sheet { window?.endSheet(sheet) }
            })
        // The sheet grows when there is more to say.
        host.sizingOptions = .preferredContentSize
        sheet.contentViewController = host
        window.beginSheet(sheet)
        Account.shared.refresh()
    }
}

@MainActor
final class Publishing: ObservableObject {
    enum Step: Equatable {
        case ready
        case sending(Double)
        case done(Cloud.Published)
        static func == (a: Step, b: Step) -> Bool {
            switch (a, b) {
            case (.ready, .ready): true
            case (.sending(let x), .sending(let y)): x == y
            case (.done(let x), .done(let y)): x.id == y.id
            default: false
            }
        }
    }
    @Published private(set) var step = Step.ready
    @Published private(set) var trouble: String?
    /// The book this comic already is, as it stands on the shelf.
    @Published private(set) var before: Cloud.Shelved?
    @Published var asNew = false
    @Published private(set) var cover: CGImage?
    private weak var document: ComicDocument?
    private var task: Task<Void, Never>?

    init(_ document: ComicDocument) {
        self.document = document
        let comic = document.editor.comic
        let store = document.editor.store
        Task {
            cover = await Task.detached(priority: .userInitiated) {
                comic.pages.first.flatMap { Exporter(comic, store: store).bitmap($0, scale: 1.2) }
            }.value
        }
    }

    /// Whether it is on this person’s shelf already.
    func lookUp() async {
        guard let c = Account.shared.connection, let handle = c.account?.profile?.handle, let p = document?.publication,
            p.isHere(c.server, handle)
        else {
            before = nil
            return
        }
        before = try? await c.cloud.book(p.book)
    }

    func go(_ visibility: String) {
        guard let document, let c = Account.shared.connection, let handle = c.account?.profile?.handle else { return }
        let comic = document.editor.comic
        let store = document.editor.store
        let book = asNew ? nil : before?.id
        trouble = nil
        step = .sending(0)
        let report: @Sendable (Double) -> Void = { p in
            Task { @MainActor [weak self] in if let self, case .sending(let q) = step, p > q { step = .sending(p) } }
        }
        task = Task {
            do {
                // Drawing the pages takes about as long as sending them.
                let making = Task.detached(priority: .userInitiated) {
                    try Edition(comic, store: store, book: book) {
                        try Task.checkCancellation()
                        report($0 / 2)
                    }
                }
                let edition = try await withTaskCancellationHandler {
                    try await making.value
                } onCancel: {
                    making.cancel()
                }
                let out = try await c.cloud.publish(edition, visibility: visibility) { report(0.5 + $0 / 2) }
                document.published(as: Publication(server: c.server.absoluteString, owner: handle, book: out.id, url: out.url))
                step = .done(out)
            } catch is CancellationError { step = .ready } catch {
                step = .ready
                trouble = error.localizedDescription
            }
        }
    }

    func stop() { task?.cancel() }
}

struct PublishView: View {
    @ObservedObject var work: Publishing
    @ObservedObject var editor: Editor
    var close: () -> Void
    @ObservedObject private var account = Account.shared
    @AppStorage("visibility") private var visibility = "public"
    @State private var copied = false

    private var title: Binding<String> {
        Binding(
            get: { editor.comic.title == "Untitled" ? "" : editor.comic.title },
            set: { v in editor.change("Title", merge: "title") { $0.title = v.isEmpty ? "Untitled" : v } })
    }
    private var isNew: Bool { work.asNew || work.before == nil }
    private var isFull: Bool { isNew && account.me?.isFull == true }
    /// What was chosen last time stays chosen for when there is room again.
    private var readers: Binding<String> { Binding(get: { isFull ? "private" : visibility }, set: { visibility = $0 }) }

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            cover.frame(width: 190)
            VStack(alignment: .leading, spacing: 0) {
                switch work.step {
                case .done(let book): done(book)
                default: if account.me?.profile != nil { ready } else { away }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        }
        .padding(26).frame(width: 620)
        .task(id: account.me?.profile) { await work.lookUp() }
        .animation(.easeOut(duration: 0.2), value: account.pairing?.user_code)
    }

    private var cover: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let c = work.cover {
                    Image(decorative: c, scale: 1).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Color.white.aspectRatio(editor.comic.size.width / editor.comic.size.height, contentMode: .fit)
                }
            }
            .frame(maxHeight: 300).overlay(Rectangle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5)).shadow(
                color: .black.opacity(0.28), radius: 9, y: 5)
            if case .done = work.step {
                Stamp(text: "OUT NOW!").frame(width: 170, height: 96).offset(x: 34, y: 26).transition(
                    .scale(scale: 2.2).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.35), value: work.step)
        .accessibilityLabel("The cover")
    }

    // MARK: The three things it can be showing

    /// No account yet, or one without a page.
    private var away: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Put it on a page of your own").font(.title2.weight(.semibold))
            if account.connection != nil {
                Text(
                    account.me == nil
                        ? "Suddenly on the web can’t be reached right now. Check your internet connection."
                        : "Choose the address and name for your page in the browser. Then come back here."
                ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if account.me != nil { Button("Set Up My Page…") { account.visit("app") } }
            } else {
                Text(
                    "Your comics stand on a shelf like books, on a page you design yourself. People read them in the browser, panel by panel. An account is free."
                ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ConnectView()
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            }
        }
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 16) {
            questions.disabled(work.step != .ready)
            if let t = work.trouble { Text(t).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            if case .sending(let p) = work.step {
                HStack(spacing: 12) {
                    ProgressView(value: p) { Text(p < 0.5 ? "Drawing the pages" : "Sending").font(.callout).foregroundStyle(.secondary) }
                    Button("Stop") { work.stop() }.keyboardShortcut(.cancelAction)
                }
            } else {
                HStack {
                    Spacer()
                    Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                    Button(isNew ? "Publish" : "Publish Edition \((work.before?.edition ?? 0) + 1)") { work.go(readers.wrappedValue) }
                        .keyboardShortcut(.defaultAction).disabled(title.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Title").font(.headline)
                TextField("What is it called?", text: title).textFieldStyle(.roundedBorder).font(.title3)
            }
            if let b = work.before {
                VStack(alignment: .leading, spacing: 8) {
                    if !work.asNew {
                        Text("Edition \(b.edition + 1)").font(.headline)
                        Text("“\(b.title)” is on your shelf already. Whoever can read it now gets this edition instead.").foregroundStyle(
                            .secondary
                        ).fixedSize(horizontal: false, vertical: true)
                    }
                    Toggle("Make it a new book instead", isOn: $work.asNew)
                }
            }
            if isNew {
                Picker(selection: readers) {
                    choice("Everybody", "It goes on your page, \(account.address ?? "").", "public").disabled(isFull)
                    choice("People with the link", "It isn’t listed on your page.", "link").disabled(isFull)
                    choice("Only me", "Show it to the world later.", "private")
                } label: {
                    Text("Who can read it?").font(.headline)
                }.pickerStyle(.radioGroup).labelsHidden()
                if isFull, let me = account.me {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(me.fullWords + " Publish this one for yourself, or let them read everything you make.").fixedSize(
                            horizontal: false, vertical: true)
                        Button("See the Plans…") { account.visit("app/plan") }
                    }
                }
            }
        }
    }

    private func choice(_ name: String, _ what: String, _ tag: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name)
            Text(what).font(.callout).foregroundStyle(.secondary)
        }.padding(.vertical, 3).tag(tag)
    }

    private func done(_ book: Cloud.Published) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(book.new ? "It’s out" : "Edition \(book.edition) is out").font(.title2.weight(.semibold))
            Text(
                ["public": "Everybody can read it now.", "link": "Send people the link. It isn’t listed on your page."][book.visibility]
                    ?? "Only you can see it. You can change that whenever you like."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(book.url.replacingOccurrences(of: #"^https?://"#, with: "", options: .regularExpression)).lineLimit(1).truncationMode(
                    .middle
                ).textSelection(.enabled)
                Spacer(minLength: 8)
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.app.put(book.url)
                    copied = true
                }
            }
            .padding(10).background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(0.05)))
            HStack {
                Button("Read It") { Browser.open(book.url) }
                Button("Dress the Book…") { Browser.open(book.edit) }
            }
            Text("In your shelf on the web you can bind it like a real book and add a blurb.").font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// A sound effect, drawn the way the comic draws it.
struct Stamp: View {
    var text: String
    var body: some View {
        Drawing { ctx, size in
            var e = EffectPreset.all[0].effect(text)
            e.id = PanelPane.steady
            let r = EffectArt(e).reach(e)
            sample(
                [.effect(e)], ctx, size, min(size.width / r.width, size.height / (r.height + r.width * abs(sin(e.rotation)) * 0.6)) * 0.94)
        }
        .accessibilityHidden(true)
    }
}
