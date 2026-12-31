import AppKit
import Combine
import ComicCore
import SwiftUI
import UniformTypeIdentifiers

@objc(ComicDocument)
final class ComicDocument: NSDocument {
    private(set) var editor = Editor(Comic(), store: AssetStore())

    override init() {
        super.init()
        hasUndoManager = true
        editor.document = self
    }

    /// A new, unsaved document holding `comic`.
    static func open(_ comic: Comic, store: AssetStore) -> ComicDocument {
        let d = ComicDocument()
        d.replace(comic, store)
        NSDocumentController.shared.addDocument(d)
        d.makeWindowControllers()
        d.showWindows()
        return d
    }

    private func replace(_ comic: Comic, _ store: AssetStore) {
        editor = Editor(comic, store: store)
        editor.document = self
        for w in windowControllers { (w as? ComicWindowController)?.show(editor) }
        // Until it is saved, the window goes by the comic’s own title.
        naming = editor.$comic.map(\.title).removeDuplicates().sink { [weak self] title in
            guard let self, fileURL == nil else { return }
            if title.isEmpty || title == "Untitled" {
                // Clearing the name would leave AppKit calling it "Untitled -1".
                guard let plainName else { return }
                displayName = plainName
            } else {
                if plainName == nil { plainName = displayName }
                displayName = title
            }
            for w in windowControllers { w.synchronizeWindowTitleWithDocumentName() }
        }
    }
    private var naming: AnyCancellable?, plainName: String?

    override class var autosavesInPlace: Bool { true }
    override func makeWindowControllers() {
        addWindowController(ComicWindowController(editor))
        Welcome.close()
    }

    /// The package as it was last read or written, and the first page as it last looked in the Finder.
    private var package: FileWrapper?
    private var cover: (comic: Comic, png: Data)?
    /// The comic as it is on disk, and as it will be once the save under way is done.
    private var base: Comic?, saving: Comic?
    /// The book on the web it was published as.
    private(set) var publication: Publication?

    func published(as p: Publication) {
        publication = p
        updateChangeCount(.changeDone)
    }

    override func read(from url: URL, ofType type: String) throws {
        // Files on a disk that can be pulled out are read in full; the rest can stay where they are.
        let fixed = (try? url.resourceValues(forKeys: [.volumeIsInternalKey]))?.volumeIsInternal == true
        try read(from: FileWrapper(url: url, options: fixed ? .immediate : [.immediate, .withoutMapping]), ofType: type)
    }

    override func read(from wrapper: FileWrapper, ofType type: String) throws {
        let (comic, store) = try ComicPackage.read(wrapper)
        package = wrapper
        cover = nil
        base = comic
        publication = ComicPackage.publication(in: wrapper)
        replace(comic, store)
    }

    // MARK: Changes from outside

    /// An agent or the command line has changed the file. The person sees it happen, and can undo it.
    nonisolated override func presentedItemDidChange() {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.lookAgain() } }
    }

    private func lookAgain() {
        guard let url = fileURL, let base, let json = try? Data(contentsOf: url.appendingPathComponent("comic.json")),
            let theirs = try? ComicPackage.decode(json)
        else { return }
        let faces =
            (try? Data(contentsOf: url.appendingPathComponent("faces.json"))) != package?.fileWrappers?["faces.json"]?.regularFileContents
        let book =
            (try? Data(contentsOf: url.appendingPathComponent("published.json")))
            != package?.fileWrappers?["published.json"]?.regularFileContents
        // Our own saves come by here too.
        guard theirs != base || faces || book, let new = try? FileWrapper(url: url, options: .immediate),
            let (comic, store) = try? ComicPackage.read(new)
        else { return }
        package = new
        self.base = comic
        publication = ComicPackage.publication(in: new)
        // Otherwise the next save would think it is about to write over somebody else’s work.
        fileModificationDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        editor.takeIn(comic, store, since: base, ComicFile.mark(on: url))
    }

    override func fileWrapper(ofType type: String) throws -> FileWrapper {
        var front = editor.comic
        front.pages = Array(front.pages.prefix(1))
        front.script = ""
        front.cast = []
        front.sheet = nil
        front.drawn = nil
        if cover?.comic != front {
            cover = Exporter(front, store: editor.store).bitmap(front.pages[0], scale: 0.7).flatMap(Exporter.png).map { (front, $0) }
        }
        let new = try ComicPackage.wrapper(
            editor.comic, store: editor.store, thumbnail: cover?.png, publication: publication, updating: package)
        package = new
        saving = editor.comic
        return new
    }

    /// Not the async one: when somebody else wants to write to the file, this has to go on from where macOS asked for it, or it waits for itself.
    override func save(
        to url: URL, ofType type: String, for operation: NSDocument.SaveOperationType, completionHandler: @escaping (Error?) -> Void
    ) {
        // The comic takes its title from the file unless it was given one.
        if operation != .autosaveElsewhereOperation, editor.comic.title == "Untitled" || editor.comic.title.isEmpty {
            editor.retitle(url.deletingPathExtension().lastPathComponent)
        }
        super.save(to: url, ofType: type, for: operation) { [weak self] problem in
            if problem == nil, let self {
                if operation != .autosaveElsewhereOperation, operation != .saveToOperation, let saving = self.saving { base = saving }
                Desk.tidy()
            }
            completionHandler(problem)
        }
    }

    /// Opened by an agent, a window stays behind the others and never comes to the front, so this is where it is heard of.
    override func showWindows() {
        super.showWindows()
        Desk.tidy()
    }
    override func close() {
        super.close()
        Desk.tidy()
    }

    // MARK: Printing

    override func printOperation(withSettings settings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        let info = printInfo.copy() as! NSPrintInfo
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.orientation = editor.comic.size.width > editor.comic.size.height ? .landscape : .portrait
        return NSPrintOperation(view: PrintView(editor.comic, store: editor.store, paper: info.paperSize), printInfo: info)
    }
}

/// One comic page to a sheet, as large as fits.
private final class PrintView: NSView {
    let comic: Comic, renderer: PageRenderer
    init(_ comic: Comic, store: AssetStore, paper: NSSize) {
        self.comic = comic
        renderer = PageRenderer(comic, store: store)
        super.init(frame: NSRect(x: 0, y: 0, width: paper.width, height: paper.height * CGFloat(comic.pages.count)))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: comic.pages.count)
        return true
    }
    override func rectForPage(_ page: Int) -> NSRect {
        let h = bounds.height / CGFloat(comic.pages.count)
        return NSRect(x: 0, y: h * CGFloat(page - 1), width: bounds.width, height: h)
    }
    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        for (i, page) in comic.pages.enumerated() {
            let r = rectForPage(i + 1)
            guard r.intersects(dirty) else { continue }
            let k = min(r.width / comic.size.width, r.height / comic.size.height)
            ctx.saveGState()
            ctx.translateBy(x: r.midX - comic.size.width * k / 2, y: r.midY - comic.size.height * k / 2)
            ctx.scaleBy(x: k, y: k)
            renderer.draw(page, in: ctx, scale: 300 / 72 * k)
            ctx.restoreGState()
        }
    }
}

final class ComicWindowController: NSWindowController, NSToolbarDelegate, NSMenuItemValidation {
    private(set) var editor: Editor
    private(set) var casting: Casting
    private var host: CanvasHost!
    private let split = NSSplitViewController()
    private var tools: NSToolbarItemGroup?
    private var watching = Set<AnyCancellable>()
    private let zoom = ZoomLabel()

    init(_ editor: Editor) {
        self.editor = editor
        casting = Casting(editor)
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1400, height: 900)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: min(1320, screen.width * 0.9), height: min(900, screen.height * 0.92)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.minSize = NSSize(width: 820, height: 520)
        window.toolbarStyle = .unified
        window.tabbingMode = .preferred
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentViewController = split
        let bar = NSToolbar(identifier: "Comic")
        bar.delegate = self
        bar.displayMode = .iconOnly
        bar.centeredItemIdentifiers = [.tools]
        window.toolbar = bar
        window.setContentSize(NSSize(width: min(1320, screen.width * 0.9), height: min(900, screen.height * 0.92)))
        window.center()
        show(editor)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ editor: Editor) {
        if editor !== self.editor { casting = Casting(editor) }
        self.editor = editor
        watching = []
        host = CanvasHost(editor)
        host.zoomed = { [zoom] in zoom.value = $0 }

        let left = NSSplitViewItem(sidebarWithViewController: NSHostingController(rootView: Sidebar(editor: editor, casting: casting)))
        left.minimumThickness = 200
        left.maximumThickness = 420
        left.canCollapse = true
        let middle = NSViewController()
        let status = NSHostingView(
            rootView: StatusBar(
                editor: editor, zoom: zoom, fit: { [weak self] in self?.host.fit() }, step: { [weak self] in self?.host.zoom(by: $0) }))
        let stage = NSView()
        for v in [host!, status] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            stage.addSubview(v)
        }
        middle.view = stage
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: stage.safeAreaLayoutGuide.topAnchor),
            host.leadingAnchor.constraint(equalTo: stage.safeAreaLayoutGuide.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: stage.safeAreaLayoutGuide.trailingAnchor),
            host.bottomAnchor.constraint(equalTo: status.topAnchor), status.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            status.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            status.bottomAnchor.constraint(equalTo: stage.bottomAnchor), status.heightAnchor.constraint(equalToConstant: 30),
        ])
        let center = NSSplitViewItem(viewController: middle)
        center.minimumThickness = 360
        let right = NSSplitViewItem(
            inspectorWithViewController: NSHostingController(
                rootView: Inspector(
                    editor: editor,
                    choosePicture: { [weak self] in self?.host.canvas.choosePicture(for: self?.editor.selectedPanels.first?.id) })))
        right.minimumThickness = 264
        right.maximumThickness = 340
        right.canCollapse = true
        split.splitViewItems = [left, center, right]
        editor.$tool.receive(on: RunLoop.main).sink { [weak self] t in
            self?.tools?.selectedIndex = Tool.allCases.firstIndex(of: t) ?? 0
            self?.host.canvas.window?.invalidateCursorRects(for: self!.host.canvas)
        }.store(in: &watching)
        DispatchQueue.main.async { [weak self] in
            self?.window?.makeFirstResponder(self?.host.canvas)
            self?.host.fit(animated: false)
        }
    }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .toggleSidebar, .sidebarTrackingSeparator, .tools, .flexibleSpace, .picture, .assistant, .read, .export, .publish,
            .inspectorTrackingSeparator, .flexibleSpace, .toggleInspector,
        ]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space, .letter]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool)
        -> NSToolbarItem?
    {
        func button(_ label: String, _ symbol: String, _ tip: String, _ action: Selector) -> NSToolbarItem {
            let i = NSToolbarItem(itemIdentifier: id)
            i.label = label
            i.toolTip = tip
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            i.target = self
            i.action = action
            i.isBordered = true
            return i
        }
        switch id {
        case .tools:
            let g = NSToolbarItemGroup(
                itemIdentifier: id,
                images: Tool.allCases.map { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.name) ?? NSImage() },
                selectionMode: .selectOne,
                labels: Tool.allCases.map(\.name), target: self, action: #selector(pickTool(_:)))
            for (i, t) in zip(g.subitems, Tool.allCases) { i.toolTip = "\(t.name) (\(t.key.uppercased()))" }
            g.label = "Tools"
            g.selectedIndex = 0
            tools = g
            return g
        case .picture: return button("Picture", "photo.badge.plus", "Add pictures", #selector(addPictures(_:)))
        case .letter: return button("Letter", "text.bubble", "Place the script’s words on the pages", #selector(letterPages(_:)))
        case .read: return button("Read", "book", "Read the comic panel by panel", #selector(readComic(_:)))
        case .export: return button("Export", "square.and.arrow.up", "Export as PDF, images or a comic archive", #selector(exportComic(_:)))
        case .publish: return button("Publish", "globe", "Put it on your page on the web", #selector(publishComic(_:)))
        case .assistant: return button("Assistant", "sparkles", "Write or draw with AI", #selector(openAssistant(_:)))
        default: return nil
        }
    }

    @objc private func pickTool(_ g: NSToolbarItemGroup) {
        editor.tool = Tool.allCases[g.selectedIndex]
        window?.makeFirstResponder(host.canvas)
    }

    // MARK: Commands from the menu bar

    @objc func useTool(_ m: NSMenuItem) { editor.tool = Tool.allCases[m.tag] }
    @objc func addPictures(_ s: Any?) { host.canvas.choosePicture(for: editor.selectedPanels.first?.id) }
    @objc func addPage(_ s: Any?) { editor.addPage() }
    @objc func duplicatePage(_ s: Any?) { editor.duplicatePage() }
    @objc func deletePage(_ s: Any?) { editor.deletePage() }
    @objc func addCover(_ s: Any?) { editor.putOn(.cover) }
    @objc func addBackCover(_ s: Any?) { editor.putOn(.back) }
    @objc func tellStories(_ s: Any?) { editor.tellStories(editor.comic.style.storybook == nil) }
    @objc func nextPage(_ s: Any?) { editor.pageIndex = min(editor.comic.pages.count - 1, editor.pageIndex + 1) }
    @objc func previousPage(_ s: Any?) { editor.pageIndex = max(0, editor.pageIndex - 1) }
    @objc func fitLayout(_ s: Any?) { editor.fitLayoutToPictures() }
    @objc func fitLayoutSlanted(_ s: Any?) { editor.fitLayoutToPictures(dynamic: true) }
    @objc func splitAcross(_ s: Any?) { editor.splitSelected(.across) }
    @objc func splitDown(_ s: Any?) { editor.splitSelected(.down) }
    @objc func removePanel(_ s: Any?) { editor.removeSelectedPanels() }
    @objc func duplicateItems(_ s: Any?) { editor.duplicateSelection() }
    @objc func bringToFront(_ s: Any?) { editor.reorder(toFront: true) }
    @objc func sendToBack(_ s: Any?) { editor.reorder(toFront: false) }
    @objc func joinBalloons(_ s: Any?) { editor.joinSelection() }
    @objc func separateBalloons(_ s: Any?) { editor.separateSelection() }
    @objc func letterPage(_ s: Any?) { editor.letterPages(editor.pageIndex..<editor.pageIndex + 1) }
    @objc func letterPages(_ s: Any?) { editor.letterPages() }
    @objc func buildPages(_ s: Any?) { editor.buildPagesFromScript() }
    @objc func zoomIn(_ s: Any?) { host.zoom(by: 1.25) }
    @objc func zoomOut(_ s: Any?) { host.zoom(by: 0.8) }
    @objc func actualSize(_ s: Any?) { host.actualSize() }
    @objc func zoomToFit(_ s: Any?) { host.fit() }
    @objc func exportComic(_ s: Any?) { ExportPanel.show(for: editor, over: window!) }
    @objc func publishComic(_ s: Any?) { if let d = document as? ComicDocument { PublishPanel.show(for: d, over: window!) } }
    @objc func openAssistant(_ s: Any?) { AssistantPanel.show(for: editor, over: window!) }
    @objc func matchPictures(_ s: Any?) { editor.matchPictures() }
    @objc func readComic(_ s: Any?) { Reader.show(editor) }
    @objc func showPages(_ s: Any?) { show(.pages) }
    @objc func showScript(_ s: Any?) { show(.script) }
    @objc func showCast(_ s: Any?) { show(.cast) }
    private func show(_ tab: Sidebar.Tab) {
        editor.sidebar = tab
        split.splitViewItems[0].animator().isCollapsed = false
    }

    func validateMenuItem(_ m: NSMenuItem) -> Bool {
        switch m.action {
        case #selector(showPages(_:)):
            m.state = editor.sidebar == .pages ? .on : .off
            return true
        case #selector(showScript(_:)):
            m.state = editor.sidebar == .script ? .on : .off
            return true
        case #selector(showCast(_:)):
            m.state = editor.sidebar == .cast ? .on : .off
            return true
        case #selector(useTool(_:)):
            m.state = Tool.allCases[m.tag] == editor.tool ? .on : .off
            return true
        case #selector(addCover(_:)): return editor.comic.front == nil
        case #selector(addBackCover(_:)): return editor.comic.back == nil
        case #selector(tellStories(_:)):
            m.state = editor.comic.style.storybook == nil ? .off : .on
            return true
        case #selector(nextPage(_:)): return editor.pageIndex < editor.comic.pages.count - 1
        case #selector(previousPage(_:)): return editor.pageIndex > 0
        case #selector(splitAcross(_:)), #selector(splitDown(_:)): return editor.selectedPanels.count == 1
        case #selector(removePanel(_:)): return !editor.selectedPanels.isEmpty && editor.page.root.panels.count > 1
        case #selector(duplicateItems(_:)), #selector(bringToFront(_:)), #selector(sendToBack(_:)): return !editor.selectedElements.isEmpty
        case #selector(joinBalloons(_:)): return editor.canJoin
        case #selector(separateBalloons(_:)): return editor.isJoined
        // The script has nothing to say about the covers.
        case #selector(letterPage(_:)), #selector(matchPictures(_:)): return !editor.comic.script.isEmpty && editor.page.role == nil
        case #selector(letterPages(_:)), #selector(buildPages(_:)): return !editor.comic.script.isEmpty
        default: return true
        }
    }
}

extension NSToolbarItem.Identifier {
    static let tools = Self("tools"), picture = Self("picture"), letter = Self("letter"), assistant = Self("assistant"),
        export = Self("export"), publish = Self("publish"), read = Self("read")
}

extension Desk {
    /// Tells agents which comics are open, the front one first.
    @MainActor static func tidy() { DispatchQueue.main.async { write(NSApp.orderedDocuments.compactMap(\.fileURL)) } }
}

final class ZoomLabel: ObservableObject { @Published var value: CGFloat = 1 }

/// The strip under the canvas: what the tool does, what is going on, and where you are.
struct StatusBar: View {
    @ObservedObject var editor: Editor
    @ObservedObject var zoom: ZoomLabel
    var fit: () -> Void
    var step: (CGFloat) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let w = editor.work {
                if let p = w.progress { ProgressView(value: p).frame(width: 90) } else { ProgressView().controlSize(.small) }
                Text(w.title + "…").lineLimit(1)
                Button("Stop") { editor.cancelWork() }.buttonStyle(.link)
            } else if let n = editor.notice {
                Text(n).lineLimit(1).foregroundStyle(.primary)
            } else if editor.typing != nil {
                Text(
                    editor.selectedEffect == nil
                        ? "Return finishes. Option-Return starts a new line. Command-I stresses a word." : "Return finishes."
                ).lineLimit(1)
            } else {
                Text(editor.tool.hint).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Button {
                    editor.pageIndex -= 1
                } label: {
                    Image(systemName: "chevron.left").frame(width: 18, height: 18).contentShape(Rectangle())
                }.disabled(editor.pageIndex == 0).accessibilityLabel("Previous page")
                Text(editor.pageLabel).monospacedDigit()
                Button {
                    editor.pageIndex += 1
                } label: {
                    Image(systemName: "chevron.right").frame(width: 18, height: 18).contentShape(Rectangle())
                }.disabled(editor.pageIndex >= editor.comic.pages.count - 1).accessibilityLabel("Next page")
            }
            Divider().frame(height: 14)
            HStack(spacing: 2) {
                Button {
                    step(0.8)
                } label: {
                    Image(systemName: "minus").frame(width: 18, height: 18).contentShape(Rectangle())
                }.accessibilityLabel("Zoom out")
                Button {
                    fit()
                } label: {
                    Text("\(Int((zoom.value * 100).rounded()))%").monospacedDigit().frame(minWidth: 38)
                }.help("Fit the page in the window")
                Button {
                    step(1.25)
                } label: {
                    Image(systemName: "plus").frame(width: 18, height: 18).contentShape(Rectangle())
                }.accessibilityLabel("Zoom in")
            }
        }
        .buttonStyle(.plain)
        .font(.callout).foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
