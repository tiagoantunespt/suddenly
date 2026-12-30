import AppKit
import ComicCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum Welcome {
    private static var window: NSWindow?
    /// What the window is on: nil for the ways to start, or an idea being written down.
    final class State: ObservableObject { @Published var order: Order? }
    static let state = State()

    static func show(_ order: Order? = nil) {
        if let order { state.order = order }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 540), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.title = "Welcome to Suddenly"
            w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true; w.isRestorable = false
            let host = NSHostingView(rootView: WelcomeView())
            host.safeAreaRegions = []; host.sizingOptions = []
            w.contentView = host; w.setContentSize(NSSize(width: 860, height: 540))
            for b in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { w.standardWindowButton(b)?.isHidden = true }
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    static func close() { window?.orderOut(nil); state.order = nil }

    static func make(_ order: Order) {
        var comic = Comic(size: order.size)
        // Until there is a script, the idea itself is pencilled in.
        comic.pages = [Page(root: .panel(Panel(note: order.idea)))]
        let d = ComicDocument.open(comic, store: AssetStore())
        close()
        d.editor.make(order)
    }

    static func blank(_ size: PageSize) {
        var comic = Comic(size: size)
        let t = LayoutTemplate.suited(to: size).first { $0.name == "Classic" || $0.name == "Gag strip" } ?? LayoutTemplate.suited(to: size)[0]
        comic.pages = [Page(root: t.make(size: comic.frame.size, gutter: comic.style.gutter))]
        ComicDocument.open(comic, store: AssetStore()).editor.given = comic.pages[0].root; close()
    }

    static func start(with pictures: [PictureSource], size: PageSize = .comicBook) {
        let d = ComicDocument.open(Comic(size: size), store: AssetStore())
        close()
        d.editor.importPictures(pictures) { ids in d.editor.place(ids); d.editor.undo?.removeAllActions() }
    }

    static func openSample() {
        let (comic, store) = SampleComic.make()
        _ = ComicDocument.open(comic, store: store); close()
    }
}

struct WelcomeView: View {
    @ObservedObject private var state = Welcome.state
    @State private var size = PageSize.comicBook
    @State private var over = false
    @State private var recents: [URL] = []
    @State private var picture: CGImage?

    var body: some View {
        HStack(spacing: 0) {
            splash.frame(width: 440)
            if let order = state.order { MakeView(order: Binding(get: { state.order ?? order }, set: { state.order = $0 })) { state.order = nil } } else { ways }
        }
        .frame(width: 860, height: 540)
        .ignoresSafeArea()
        .overlay { if over { Rectangle().strokeBorder(Color(nsColor: .pencil), lineWidth: 5).allowsHitTesting(false) } }
        .onDrop(of: [.fileURL, .image], isTargeted: $over) { drop($0) }
        .onAppear { recents = NSDocumentController.shared.recentDocumentURLs }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in recents = NSDocumentController.shared.recentDocumentURLs }
    }

    private var ways: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Make a comic").font(.title2.weight(.semibold)).padding(.bottom, 14)
            Picker("Page", selection: $size) { ForEach(PageSize.all, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.menu).fixedSize().padding(.bottom, 14)
            row("sparkles", "From an Idea…", "Say what happens, and it is written and drawn") { state.order = Order(size: size) }
            row("photo.on.rectangle.angled", "From Pictures…", "Lays them out to fit, then inks them") { pick() }
            row("rectangle.split.2x2", "Blank Pages", "Start with empty panels") { Welcome.blank(size) }
            row("book", "Open the Sample", "A finished two-page story to take apart") { Welcome.openSample() }
            row("folder", "Open…", "A comic you saved earlier") { NSDocumentController.shared.openDocument(nil) }
            if !recents.isEmpty {
                Text("Recent").font(.headline).padding(.top, 20).padding(.bottom, 4)
                ForEach(recents.prefix(4), id: \.self) { u in
                    Button { NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { d, _, e in if d != nil { Welcome.close() } else if let e { NSApp.presentError(e) } } } label: {
                        Text(u.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle)
                    }.buttonStyle(.link).padding(.vertical, 2)
                }
            }
            Spacer(minLength: 0)
            Text("Or drop pictures anywhere in this window.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 28).padding(.top, 46).padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var splash: some View {
        Group { if let picture { Image(decorative: picture, scale: 2).resizable() } else { Color(cgColor: Ink.yellow.cgColor) } }
            .animation(.easeOut(duration: 0.2), value: picture == nil)
            .accessibilityElement().accessibilityLabel("Suddenly, it’s a comic.")
            .task { if picture == nil { picture = await Task.detached(priority: .userInitiated) { SampleComic.splash(scale: 2) }.value } }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
        WelcomeRow(symbol: symbol, title: title, detail: detail, action: action)
    }

    private func pick() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .folder]; p.allowsMultipleSelection = true; p.canChooseDirectories = true
        p.message = "Choose the pictures for your comic, or a folder of them."
        if p.runModal() == .OK { Welcome.start(with: p.urls.flatMap(CanvasView.expand).map { .file($0) }, size: size) }
    }

    private func drop(_ items: [NSItemProvider]) -> Bool {
        let size = size, group = DispatchGroup(), lock = NSLock()
        var found: [Int: [PictureSource]] = [:]
        for (i, item) in items.enumerated() {
            group.enter()
            if item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = item.loadObject(ofClass: URL.self) { u, _ in lock.lock(); if let u { found[i] = CanvasView.expand(u).map { .file($0) } }; lock.unlock(); group.leave() }
            } else {
                item.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in lock.lock(); if let d { found[i] = [.data(d)] }; lock.unlock(); group.leave() }
            }
        }
        group.notify(queue: .main) {
            let all = found.sorted { $0.key < $1.key }.flatMap(\.value)
            if case .file(let u)? = all.first, u.pathExtension == ComicPackage.fileExtension { NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { _, _, _ in Welcome.close() }; return }
            if !all.isEmpty { Welcome.start(with: all, size: size) }
        }
        return true
    }
}

private struct WelcomeRow: View {
    var symbol: String, title: String, detail: String, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 18)).frame(width: 28).foregroundStyle(Color(nsColor: .pencil)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) { Text(title).font(.body.weight(.medium)); Text(detail).font(.callout).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(hover ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.padding(.horizontal, -10)
    }
}
