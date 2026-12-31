import AppKit
import ComicCore

/// Reads a comic one panel at a time, moving across the page the way an eye would.
final class Reader: NSWindow {
    private static var open: Reader?

    static func show(_ editor: Editor) {
        editor.typing = nil
        open?.close()
        let screen = editor.document?.windowControllers.first?.window?.screen ?? NSScreen.main!
        let w = Reader(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .mainMenu + 1
        w.backgroundColor = .black
        w.contentView = ReaderView(editor.comic, editor.store, startAt: editor.pageIndex) { page in
            open?.close()
            open = nil
            editor.pageIndex = page
            NSCursor.unhide()
        }
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(w.contentView)
        open = w
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            w.alphaValue = 0
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.22
                w.animator().alphaValue = 1
            }
        }
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class ReaderView: NSView {
    private struct Stop {
        var page: Int
        var rect: CGRect?
        var words: String
    }

    private let comic: Comic, store: AssetStore, done: (Int) -> Void
    private var stops: [Stop] = [], at = 0
    private let stage = CALayer(), sheet = CALayer(), shade = CAShapeLayer()
    private var pages: [Int: CGImage] = [:]
    private var shown = -1

    init(_ comic: Comic, _ store: AssetStore, startAt page: Int, done: @escaping (Int) -> Void) {
        self.comic = comic
        self.store = store
        self.done = done
        super.init(frame: .zero)
        wantsLayer = true
        layer!.backgroundColor = .black
        // AppKit decides which way up its own layers are, so the page hangs from one it doesn’t manage.
        stage.isGeometryFlipped = true
        stage.anchorPoint = .zero
        sheet.anchorPoint = .zero
        shade.anchorPoint = .zero
        sheet.minificationFilter = .trilinear
        shade.fillRule = .evenOdd
        shade.fillColor = CGColor(gray: 0, alpha: 0.82)
        layer!.addSublayer(stage)
        stage.addSublayer(sheet)
        sheet.addSublayer(shade)
        for i in comic.pages.indices {
            stops.append(Stop(page: i, rect: nil, words: comic.name(of: i)))
            let closeUps = comic.closeUps(of: comic.pages[i])
            if closeUps.count > 1 { stops += closeUps.map { Stop(page: i, rect: $0.rect, words: $0.words) } }
        }
        at = stops.firstIndex { $0.page == page } ?? 0
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.frame = bounds
        CATransaction.commit()
        go(at, animated: false)
    }

    /// The part of the page in the middle of the screen, as it is really shown.
    var pageSize: CGSize { comic.bounds.size }
    var inView: CGRect {
        guard let s = stops[at].rect else { return comic.bounds }
        let shown = sheet.convert(s, to: layer)
        return bounds.contains(shown) && abs(shown.midY - bounds.midY) < 2 ? s : .null
    }

    private func image(_ i: Int) -> CGImage? {
        if let hit = pages[i] { return hit }
        let made = Exporter(comic, store: store).bitmap(comic.pages[i], scale: min(4, 5200 / max(comic.size.width, comic.size.height)))
        pages[i] = made
        pages = pages.filter { abs($0.key - i) < 2 }
        return made
    }

    private func go(_ i: Int, animated: Bool) {
        guard stops.indices.contains(i), bounds.width > 0 else { return }
        at = i
        let s = stops[i]
        let size = comic.bounds.size
        let turned = s.page != shown
        CATransaction.begin()
        if turned || !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            CATransaction.setDisableActions(true)
        } else {
            CATransaction.setAnimationDuration(0.62)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1))
        }
        if turned {
            sheet.contents = image(s.page)
            shown = s.page
        }
        let target = s.rect ?? comic.bounds
        let room = bounds.insetBy(dx: bounds.width * 0.04, dy: bounds.height * 0.04)
        let k = min(room.width / target.width, room.height / target.height)
        sheet.bounds = CGRect(origin: .zero, size: size)
        sheet.contentsGravity = .resize
        sheet.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        sheet.position = CGPoint(x: bounds.midX - target.midX * k, y: bounds.midY - target.midY * k)
        let path = CGMutablePath()
        path.addRect(comic.bounds.insetBy(dx: -4000, dy: -4000))
        path.addRect(target)
        if !CATransaction.disableActions() {
            let a = CABasicAnimation(keyPath: "path")
            a.fromValue = shade.presentation()?.path ?? shade.path
            a.toValue = path
            a.duration = 0.62
            a.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            shade.add(a, forKey: "path")
        }
        shade.path = path
        shade.opacity = s.rect == nil ? 0 : 1
        CATransaction.commit()
        setAccessibilityLabel(s.words)
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: s.words])
        // The next page is drawn ahead of time.
        let next = s.page + 1
        if comic.pages.indices.contains(next), pages[next] == nil {
            let e = Exporter(comic, store: store)
            let page = comic.pages[next]
            let scale = min(4, 5200 / max(size.width, size.height))
            DispatchQueue.global(qos: .userInitiated).async {
                let made = e.bitmap(page, scale: scale)
                DispatchQueue.main.async { [weak self] in if self?.pages[next] == nil { self?.pages[next] = made } }
            }
        }
    }

    private func step(_ d: Int) {
        if at + d >= stops.count { done(stops[at].page) } else { go(max(0, at + d), animated: true) }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    override func mouseDown(with e: NSEvent) {
        step(
            convert(e.locationInWindow, from: nil).x < bounds.width * 0.25
                ? (comic.style.rightToLeft ? 1 : -1)
                : (comic.style.rightToLeft && convert(e.locationInWindow, from: nil).x > bounds.width * 0.75 ? -1 : 1))
    }
    override func keyDown(with e: NSEvent) {
        let forward = comic.style.rightToLeft ? -1 : 1
        switch e.specialKey {
        case .rightArrow?: step(forward)
        case .leftArrow?: step(-forward)
        case .downArrow?, .pageDown?, .carriageReturn?: step(1)
        case .upArrow?, .pageUp?, .delete?: step(-1)
        default:
            if e.keyCode == 53 {
                done(stops[at].page)
            } else if e.charactersIgnoringModifiers == " " {
                step(e.modifierFlags.contains(.shift) ? -1 : 1)
            }
        }
    }
    override func cancelOperation(_ sender: Any?) { done(stops[at].page) }
}
