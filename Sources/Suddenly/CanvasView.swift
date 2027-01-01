import AppKit
import Combine
import ComicCore
import SwiftUI
import UniformTypeIdentifiers

extension NSColor {
    /// Non-photo blue: the pencil that never shows up in print. Guides and selections use it, so they never look like part of the comic.
    static let pencil = NSColor(srgbRed: 0.10, green: 0.60, blue: 0.86, alpha: 1)
    static let desk = NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.80, alpha: 1)
    }
}

/// The page on the desk, and everything the pointer can do to it.
final class CanvasView: NSView {
    static let margin: CGFloat = 56

    let editor: Editor
    private let art = ArtCache()
    private let typist = Typist.make()
    private var watching = Set<AnyCancellable>()
    private var caretOn = true
    private var blink: Timer?

    enum Grip: Equatable {
        case tail(UUID, UUID)
        case side(UUID, CGFloat)
        case corner(UUID)
        case turn(UUID)
        case cut(UUID, End)
    }
    enum End { case start, end, whole }

    private enum Drag {
        case none
        case move(id: String, from: CGPoint, elements: [Element], moved: Bool)
        case grip(id: String, Grip, from: CGPoint, original: Element?)
        case cut(id: String, PageLayout.PlacedCut, End, from: CGPoint, base: Page)
        case pan(id: String, panel: UUID, from: CGPoint, base: Page, moved: Bool)
        case knife(PageLayout.PlacedPanel?, from: CGPoint, to: CGPoint)
        case voice(from: CGPoint, to: CGPoint)
        case select(UUID)
    }
    private var drag: Drag = .none { didSet { needsDisplay = true } }
    private var hoverCut: (PageLayout.PlacedCut, End)? {
        didSet { if oldValue?.0.id != hoverCut?.0.id || oldValue?.1 != hoverCut?.1 { needsDisplay = true } }
    }
    private var dropTarget: UUID? { didSet { if oldValue != dropTarget { needsDisplay = true } } }
    private var guides: [(CGPoint, CGPoint)] = []

    init(_ editor: Editor) {
        self.editor = editor
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addSubview(typist)
        fitFrame()
        editor.pictures.ready = { [weak self] in self?.needsDisplay = true }
        editor.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.refresh() }.store(in: &watching)
        typist.changed = { [weak self] in self?.typed() }
        typist.selected = { [weak self] in self?.showCaret() }
        typist.finished = { [weak self] in self?.editor.typing = nil }
        typist.caretRect = { [weak self] in self?.caretInWindow() ?? .zero }
        typist.moveLine = { [weak self] in self?.line($0) }
        registerForDraggedTypes(
            [
                .fileURL, .png, .tiff, NSPasteboard.PasteboardType(UTType.jpeg.identifier),
                NSPasteboard.PasteboardType(UTType.heic.identifier), .string,
            ] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var zoom: CGFloat { max(enclosingScrollView?.magnification ?? 1, 0.05) }

    private func fitFrame() {
        let s = editor.comic.size
        let size = NSSize(width: s.width + Self.margin * 2, height: s.height + Self.margin * 2)
        if frame.size != size {
            setFrameSize(size)
            (enclosingScrollView?.superview as? CanvasHost)?.fitIfNeeded()
        }
    }

    private func refresh() {
        fitFrame()
        syncTyping()
        if case .none = drag { guides = [] }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    private func pagePoint(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: p.x - Self.margin, y: p.y - Self.margin)
    }
    func viewRect(_ r: CGRect) -> NSRect { r.offsetBy(dx: Self.margin, dy: Self.margin) }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let page = editor.page
        let layout = editor.layout
        let sheet = editor.comic.bounds
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: Self.margin, y: Self.margin)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2 * zoom), blur: 14 * zoom, color: CGColor(gray: 0, alpha: 0.35))
        ctx.setFillColor((page.paper ?? editor.comic.style.paper).cgColor)
        ctx.fill(sheet)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.clip(to: sheet)
        let renderer = PageRenderer(editor.comic, store: editor.store, cache: art)
        renderer.pictures = { [pictures = editor.pictures] in pictures.image(for: $0) }
        renderer.showsPlaceholders = true
        renderer.draw(page, in: ctx, scale: pictureScale)
        ctx.restoreGState()

        for p in layout.panels where p.panel.picture == nil && p.panel.backdrop.kind == .blank { drawInvitation(p, page, ctx) }
        if let room = layout.words, editor.comic.told(on: page) == nil {
            Pencil.write("Double-click to write here.", in: room.insetBy(dx: 8, dy: 0), low: false)
        }
        drawSelection(page, layout, ctx)
        drawTools(layout, ctx)
        drawCaret(ctx)
    }

    /// Pixels per point, in steps, so zooming doesn’t re-ink every picture at every size in between.
    private var pictureScale: CGFloat {
        let s = zoom * (window?.backingScaleFactor ?? 2)
        return s <= 1 ? 1 : s <= 1.5 ? 1.5 : s <= 2 ? 2 : s <= 3 ? 3 : 4
    }

    private var pencil: CGColor { NSColor.pencil.cgColor }

    private func drawInvitation(_ p: PageLayout.PlacedPanel, _ page: Page, _ ctx: CGContext) {
        let b = p.outline.inset(by: 8).bounds
        guard b.width > 24, b.height > 24 else { return }
        let covered = page.elements.contains { p.outline.contains($0.center) }
        ctx.saveGState()
        ctx.addPath(p.outline.path)
        ctx.clip()
        if !p.panel.note.isEmpty {
            Pencil.write(p.panel.note, in: b, low: covered && page.role == nil)
        } else if !covered {
            let r = min(11, b.width / 5)
            let c = b.center
            ctx.setStrokeColor(NSColor.pencil.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(1.4)
            ctx.setLineCap(.round)
            ctx.move(to: c.moved(-r / 2, 0))
            ctx.addLine(to: c.moved(r / 2, 0))
            ctx.move(to: c.moved(0, -r / 2))
            ctx.addLine(to: c.moved(0, r / 2))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawSelection(_ page: Page, _ layout: PageLayout, _ ctx: CGContext) {
        let u = 1 / zoom
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let id = dropTarget, let p = layout.placed(id) {
            ctx.addPath(p.outline.path)
            ctx.setFillColor(NSColor.pencil.withAlphaComponent(0.28).cgColor)
            ctx.fillPath()
            ctx.addPath(p.outline.path)
            ctx.setStrokeColor(pencil)
            ctx.setLineWidth(4 * u)
            ctx.strokePath()
        }
        switch editor.selection {
        case .none: break
        case .panels(let ids):
            for id in ids {
                if let p = layout.placed(id) {
                    ctx.addPath(p.outline.path)
                    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
                    ctx.setLineWidth(5 * u)
                    ctx.strokePath()
                    ctx.addPath(p.outline.path)
                    ctx.setStrokeColor(pencil)
                    ctx.setLineWidth(3 * u)
                    ctx.strokePath()
                }
            }
        case .elements:
            let isTyping = editor.typing != nil
            for e in editor.selectedElements {
                ctx.addPath(frame(of: e))
                ctx.setStrokeColor(NSColor.pencil.withAlphaComponent(isTyping ? 0.35 : 0.9).cgColor)
                ctx.setLineWidth(1.2 * u)
                ctx.setLineDash(phase: 0, lengths: isTyping ? [3 * u, 3 * u] : [])
                ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
            }
            if !isTyping { for (g, p) in grips() { draw(g, at: p, ctx) } }
        }
        for (a, b) in guides {
            ctx.setStrokeColor(NSColor.pencil.withAlphaComponent(0.8).cgColor)
            ctx.setLineWidth(u)
            ctx.move(to: a)
            ctx.addLine(to: b)
            ctx.strokePath()
        }
    }

    private func draw(_ g: Grip, at p: CGPoint, _ ctx: CGContext) {
        let u = 1 / zoom
        var r: CGFloat = 5 * u
        ctx.setLineWidth(1.5 * u)
        ctx.setStrokeColor(pencil)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.setShadow(offset: .zero, blur: 0)
        switch g {
        case .side:
            let box = CGRect(center: p, size: CGSize(width: 6 * u, height: 14 * u))
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: 3 * u, cornerHeight: 3 * u, transform: nil))
            ctx.drawPath(using: .fillStroke)
            return
        case .tail:
            ctx.setFillColor(pencil)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
            r = 5.5 * u
        default: break
        }
        let box = CGRect(center: p, size: CGSize(width: r * 2, height: r * 2))
        ctx.addEllipse(in: box)
        ctx.drawPath(using: .fillStroke)
    }

    private func drawTools(_ layout: PageLayout, _ ctx: CGContext) {
        let u = 1 / zoom
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(pencil)
        ctx.setLineCap(.round)
        switch drag {
        case .knife(let p, let a, let b):
            guard let p, let cut = Cut(from: a, to: b, in: p.polygon.bounds) else { return }
            let l = cut.line(in: p.polygon.bounds)
            ctx.saveGState()
            ctx.addPath(p.outline.path)
            ctx.clip()
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
            ctx.setLineWidth(max(editor.comic.style.gutter, 3 * u))
            ctx.move(to: l.0)
            ctx.addLine(to: l.1)
            ctx.strokePath()
            ctx.setStrokeColor(pencil)
            ctx.setLineWidth(1.6 * u)
            ctx.setLineDash(phase: 0, lengths: [6 * u, 4 * u])
            ctx.move(to: l.0)
            ctx.addLine(to: l.1)
            ctx.strokePath()
            ctx.restoreGState()
        case .voice(let a, let b):
            ctx.setLineWidth(2 * u)
            ctx.move(to: a)
            ctx.addLine(to: b)
            ctx.strokePath()
            ctx.setFillColor(pencil)
            ctx.fillEllipse(in: CGRect(center: a, size: CGSize(width: 9 * u, height: 9 * u)))
            if a.distance(to: b) > 8 * u {
                let r = CGRect(center: b, size: CGSize(width: 66, height: 30))
                ctx.setFillColor(CGColor(gray: 1, alpha: 0.9))
                ctx.addEllipse(in: r)
                ctx.drawPath(using: .fillStroke)
            }
        default: break
        }
        if editor.tool == .select, let (c, end) = hoverCut, editor.typing == nil {
            ctx.setLineWidth(2.5 * u)
            ctx.move(to: c.a)
            ctx.addLine(to: c.b)
            ctx.strokePath()
            for (p, e) in [(c.a, End.start), (c.b, End.end)] {
                ctx.setFillColor(end == e ? pencil : CGColor(gray: 1, alpha: 1))
                ctx.setLineWidth(1.5 * u)
                ctx.addEllipse(in: CGRect(center: p, size: CGSize(width: 11 * u, height: 11 * u)))
                ctx.drawPath(using: .fillStroke)
            }
        }
    }

    // MARK: Shapes on the page

    private func body(_ b: Balloon) -> CGRect { art.art(b, editor.comic.style).rect }

    private func corners(_ e: Element) -> [CGPoint] {
        let r: CGRect
        let turn: Double
        switch e {
        case .balloon(let b):
            r = body(b)
            turn = 0
        case .effect(let x):
            r = art.art(x).reach(x).offsetBy(dx: x.center.x, dy: x.center.y)
            turn = x.rotation
        case .sticker(let s):
            r = PageRenderer(editor.comic, store: editor.store).stickerRect(s)
            turn = s.rotation
        }
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            .map { $0.rotated(around: e.center, by: turn) }
    }

    private func frame(of e: Element) -> CGPath {
        if case .balloon(let b) = e { return art.art(b, editor.comic.style).outline }
        let p = CGMutablePath()
        p.addLines(between: corners(e))
        p.closeSubpath()
        return p
    }

    private func grips() -> [(Grip, CGPoint)] {
        guard editor.selectedElements.count == 1, let e = editor.selectedElements.first else { return [] }
        switch e {
        case .balloon(let b):
            let r = body(b)
            let off = 9 / zoom
            return [(.side(b.id, -1), CGPoint(x: r.minX - off, y: r.midY)), (.side(b.id, 1), CGPoint(x: r.maxX + off, y: r.midY))]
                + b.tails.map { (.tail(b.id, $0.id), $0.tip) }
        case .effect, .sticker:
            let c = corners(e)
            let top = CGPoint(x: (c[0].x + c[1].x) / 2, y: (c[0].y + c[1].y) / 2)
            let l = max(top.distance(to: e.center), 1)
            let k = (l + 18 / zoom) / l
            return c.map { (.corner(e.id), $0) } + [
                (.turn(e.id), CGPoint(x: e.center.x + (top.x - e.center.x) * k, y: e.center.y + (top.y - e.center.y) * k))
            ]
        }
    }

    private func element(at p: CGPoint) -> Element? {
        editor.page.elements.last { e in
            switch e {
            case .balloon(let b):
                let a = art.art(b, editor.comic.style)
                return a.outline.contains(p) || a.puffs.contains { $0.insetBy(dx: -2, dy: -2).contains(p) }
            // Whoever stands in a panel ends where it does, and is only where there is something of them.
            case .sticker(let s) where s.within != nil:
                return editor.layout.placed(s.within!)?.outline.contains(p) == true && editor.store.covers(s, p)
            case .sticker(let s): return editor.store.covers(s, p) || editor.selection == .elements([s.id]) && frame(of: e).contains(p)
            default: return frame(of: e).contains(p)
            }
        }
    }

    private func gutter(at p: CGPoint, _ layout: PageLayout) -> (PageLayout.PlacedCut, End)? {
        let reach = max(editor.comic.style.gutter / 2 + 1, 5 / zoom)
        for c in layout.cuts.reversed() {
            let l = max(c.a.distance(to: c.b), 1)
            let t = ((p.x - c.a.x) * (c.b.x - c.a.x) + (p.y - c.a.y) * (c.b.y - c.a.y)) / (l * l)
            guard t > -0.02, t < 1.02 else { continue }
            let q = CGPoint(x: c.a.x + (c.b.x - c.a.x) * t, y: c.a.y + (c.b.y - c.a.y) * t)
            if q.distance(to: p) <= reach {
                let near = min(0.22, 40 / zoom / l)
                return (c, t < near ? .start : t > 1 - near ? .end : .whole)
            }
        }
        return nil
    }

    private func grip(at p: CGPoint) -> Grip? {
        grips().filter { $0.1.distance(to: p) < 9 / zoom }.min { $0.1.distance(to: p) < $1.1.distance(to: p) }?.0
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .cursorUpdate, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        )
        super.updateTrackingAreas()
    }

    override func cursorUpdate(with event: NSEvent) { setCursor(at: pagePoint(event)) }
    override func mouseExited(with event: NSEvent) {
        hoverCut = nil
        NSCursor.arrow.set()
    }
    override func mouseMoved(with event: NSEvent) {
        let p = pagePoint(event)
        hoverCut = editor.tool == .select && grip(at: p) == nil && element(at: p) == nil ? gutter(at: p, editor.layout) : nil
        setCursor(at: p)
    }

    private func setCursor(at p: CGPoint) {
        if editor.tool != .select {
            NSCursor.crosshair.set()
            return
        }
        if let g = grip(at: p) {
            switch g {
            case .side: NSCursor.resizeLeftRight.set()
            default: NSCursor.pointingHand.set()
            }
            return
        }
        if let t = editor.typing, let e = editor.element(t), case .balloon(let b) = e, body(b).contains(p) {
            NSCursor.iBeam.set()
            return
        }
        if element(at: p) != nil {
            NSCursor.openHand.set()
            return
        }
        if let (c, end) = hoverCut {
            (end == .whole ? (c.cut.axis == .across ? NSCursor.resizeUpDown : .resizeLeftRight) : .pointingHand).set()
            return
        }
        if let q = editor.layout.panel(at: p), q.panel.picture != nil, editor.selection == .panels([q.id]) {
            NSCursor.openHand.set()
            return
        }
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let p = pagePoint(event)
        let layout = editor.layout
        let id = "drag-\(UUID().uuidString)"
        if let t = editor.typing {
            // A click inside the words moves the insertion point; anywhere else finishes typing.
            if case .balloon(let b)? = editor.element(t), body(b).insetBy(dx: -4, dy: -4).contains(p) {
                if event.clickCount >= 2 {
                    typist.selectAll(nil)
                } else {
                    typist.setSelectedRange(NSRange(location: position(in: b, at: p), length: 0))
                }
                return
            }
            editor.typing = nil
        }
        window?.makeFirstResponder(self)
        switch editor.tool {
        case .cut:
            drag = .knife(nil, from: p, to: p)
            return
        case .balloon:
            drag = .voice(from: p, to: p)
            return
        case .caption:
            editor.addBalloon(.caption, at: p)
            return
        case .effect:
            editor.addEffect(at: p)
            return
        case .select: break
        }
        if let g = grip(at: p) {
            let e = editor.selectedElements.first
            drag = .grip(id: id, g, from: p, original: e)
            return
        }
        if let e = element(at: p) {
            var ids: [UUID] = []
            if case .elements(let now) = editor.selection { ids = now }
            if event.modifierFlags.contains(.shift) {
                ids = ids.contains(e.id) ? ids.filter { $0 != e.id } : ids + [e.id]
                editor.selection = ids.isEmpty ? .none : .elements(ids)
            } else if !ids.contains(e.id) {
                ids = [e.id]
                editor.selection = .elements(ids)
            }
            if event.clickCount == 2 {
                startTyping(e)
                return
            }
            if event.modifierFlags.contains(.option) { editor.duplicateSelection() }
            drag = .move(id: id, from: p, elements: editor.selectedElements, moved: false)
            NSCursor.closedHand.set()
            return
        }
        if let (c, end) = gutter(at: p, layout) {
            drag = .cut(id: id, c, end, from: p, base: editor.page)
            return
        }
        if let q = layout.panel(at: p) {
            if event.modifierFlags.contains(.shift), case .panels(let now) = editor.selection {
                editor.selection = .panels(now.contains(q.id) ? now.filter { $0 != q.id } : now + [q.id])
                return
            }
            if editor.selection == .panels([q.id]), q.panel.picture != nil {
                drag = .pan(id: id, panel: q.id, from: p, base: editor.page, moved: false)
                NSCursor.closedHand.set()
            } else {
                drag = .select(q.id)
            }
            editor.selection = .panels([q.id])
            if event.clickCount == 2, q.panel.picture == nil { choosePicture(for: q.id) }
        } else {
            editor.selection = .none
            if event.clickCount == 2, let room = layout.words, room.contains(p) { write(in: room) }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = pagePoint(event)
        let shift = event.modifierFlags.contains(.shift)
        autoscroll(with: event)
        switch drag {
        case .none: break
        case .select(let id):
            // Dragging a freshly clicked picture starts moving it straight away.
            if let q = editor.layout.placed(id), q.panel.picture != nil {
                drag = .pan(id: "drag-\(UUID().uuidString)", panel: id, from: p, base: editor.page, moved: false)
            }
        case .knife(_, let a, _):
            var b = p
            if shift { if abs(p.x - a.x) > abs(p.y - a.y) { b.y = a.y } else { b.x = a.x } }
            drag = .knife(editor.layout.panel(crossedBy: a, b), from: a, to: b)
        case .voice(let a, _): drag = .voice(from: a, to: p)
        case .move(let id, let a, let originals, let moved):
            guard moved || a.distance(to: p) > 3 / zoom else { return }
            var d = CGVector(dx: p.x - a.x, dy: p.y - a.y)
            if shift { if abs(d.dx) > abs(d.dy) { d.dy = 0 } else { d.dx = 0 } }
            guides = []
            if originals.count == 1, !event.modifierFlags.contains(.command) { d = snapped(originals[0], d) }
            // Somebody dragged into another panel stands in that one from then on.
            let under = originals.count == 1 ? editor.layout.panel(at: p)?.id : nil
            editor.changePage("Move", merge: id) { page in
                for o in originals { editor.move(o, to: o.center.moved(d.dx, d.dy), within: under, on: &page) }
            }
            drag = .move(id: id, from: a, elements: originals, moved: true)
        case .grip(let id, let g, let a, let original): pull(g, id, from: a, to: p, original, shift)
        case .cut(let id, let c, let end, let a, let base): slide(c, end, id, from: a, to: p, base, shift)
        case .pan(let id, let panel, let a, let base, _):
            guard let q = editor.comic.layout(base).placed(panel), let picture = q.panel.picture else { return }
            let placed = picture.placement(of: editor.store.size(picture.asset), in: PageRenderer.pictureRect(q))
            editor.reshape("Move Picture", merge: id, from: base) { page in
                page.root.updatePanel(panel) {
                    let k: CGFloat = picture.flipped ? -1 : 1
                    let rect = PageRenderer.pictureRect(q)
                    // Start from what is really shown, so the picture never sticks at its edges.
                    let shown = CGPoint(x: (rect.midX - placed.minX) / placed.width, y: (rect.midY - placed.minY) / placed.height)
                    let hx = rect.width / placed.width / 2
                    let hy = rect.height / placed.height / 2
                    let x = max(hx, min(1 - hx, shown.x - (p.x - a.x) / placed.width))
                    let y = max(hy, min(1 - hy, shown.y - (p.y - a.y) / placed.height))
                    $0.picture?.center = CGPoint(x: k < 0 ? 1 - x : x, y: y)
                }
            }
            drag = .pan(id: id, panel: panel, from: a, base: base, moved: true)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let p = pagePoint(event)
        let last = drag
        drag = .none
        guides = []
        switch last {
        case .knife(let q, let a, let b):
            if let q, a.distance(to: b) > 12 / zoom {
                editor.cut(q.id, from: a, to: b)
                editor.tool = .select
            }
        case .voice(let a, let b):
            if a.distance(to: b) > 20 / zoom {
                editor.addBalloon(.speech, at: b, tip: a)
            } else {
                editor.addBalloon(.speech, at: p, tip: editor.voice(near: p))
            }
        default: break
        }
        setCursor(at: p)
    }

    /// Lines things up with the middle of their panel.
    private func snapped(_ e: Element, _ d: CGVector) -> CGVector {
        let c = e.center.moved(d.dx, d.dy)
        guard let p = editor.layout.panel(at: c) else { return d }
        var out = d
        let b = p.bounds
        let near = 4 / zoom
        if abs(c.x - b.midX) < near {
            out.dx = b.midX - e.center.x
            guides.append((CGPoint(x: b.midX, y: b.minY), CGPoint(x: b.midX, y: b.maxY)))
        }
        for other in editor.page.elements where other.id != e.id && p.outline.contains(other.center) {
            if guides.isEmpty, abs(c.x - other.center.x) < near {
                out.dx = other.center.x - e.center.x
                guides.append(
                    (CGPoint(x: other.center.x, y: min(c.y, other.center.y)), CGPoint(x: other.center.x, y: max(c.y, other.center.y))))
            }
        }
        return out
    }

    private func pull(_ g: Grip, _ key: String, from a: CGPoint, to p: CGPoint, _ original: Element?, _ shift: Bool) {
        guard let original else { return }
        switch (g, original) {
        case (.tail(_, let tail), _):
            editor.editBalloon("Move Tail", merge: key) { b in
                if let i = b.tails.firstIndex(where: { $0.id == tail }) { b.tails[i].tip = p }
            }
        case (.side(_, let side), .balloon(let b)):
            let w = body(b).width + (p.x - a.x) * side * 2
            editor.editBalloon("Reshape Balloon", merge: key) { $0.width = max(24, w) }
        case (.corner, _):
            let c = original.center
            let k = max(0.08, p.distance(to: c) / max(a.distance(to: c), 1))
            if case .sticker(let o) = original {
                editor.editSticker("Resize", merge: key) { $0.width = min(3000, max(12, o.width * k)) }
                return
            }
            editor.editElements("Resize", merge: key) { e in
                switch (e, original) {
                case (.effect(var x), .effect(let o)):
                    x.size = min(600, max(8, o.size * k))
                    let q = x.size / o.size
                    x.outlineWidth = o.outlineWidth * q
                    x.depth = o.depth * q
                    e = .effect(x)
                default: break
                }
            }
        case (.turn, _):
            let c = original.center
            var t = atan2(p.y - c.y, p.x - c.x) + .pi / 2
            if t > .pi { t -= 2 * .pi }
            if shift { t = (t / (.pi / 12)).rounded() * .pi / 12 } else if abs(t) < 0.03 { t = 0 }
            if case .sticker = original {
                editor.editSticker("Turn", merge: key) { $0.rotation = t }
                return
            }
            editor.editElements("Turn", merge: key) { e in
                switch e {
                case .effect(var x):
                    x.rotation = t
                    e = .effect(x)
                default: break
                }
            }
        default: break
        }
    }

    private func slide(_ c: PageLayout.PlacedCut, _ end: End, _ key: String, from a: CGPoint, to p: CGPoint, _ base: Page, _ shift: Bool) {
        let across = c.cut.axis == .across
        let length = across ? c.parent.height : c.parent.width
        var by = Double((across ? p.y - a.y : p.x - a.x) / max(length, 1))
        guides = []
        if end == .whole {
            // Line up with the other gutters on the page.
            let mid = across ? (c.a.y + c.b.y) / 2 : (c.a.x + c.b.x) / 2
            let now = mid + CGFloat(by) * length
            for o in editor.comic.layout(base).cuts where o.id != c.id && o.cut.axis == c.cut.axis {
                let at = across ? (o.a.y + o.b.y) / 2 : (o.a.x + o.b.x) / 2
                if abs(at - now) < 4 / zoom {
                    by = Double((at - mid) / max(length, 1))
                    guides = [(o.a, o.b)]
                    break
                }
            }
            by = max(0.06 - min(c.cut.start, c.cut.end), min(0.94 - max(c.cut.start, c.cut.end), by))
        }
        editor.reshape(end == .whole ? "Move Gutter" : "Slant Gutter", merge: key, from: base) { page in
            page.root.updateCut(c.id) { cut in
                func keep(_ v: Double) -> Double { max(0.03, min(0.97, v)) }
                switch end {
                case .whole:
                    cut.start = c.cut.start + by
                    cut.end = c.cut.end + by
                case .start:
                    cut.start = keep(c.cut.start + by)
                    if abs(cut.start - cut.end) < 0.012 || shift { cut.start = cut.end }
                case .end:
                    cut.end = keep(c.cut.end + by)
                    if abs(cut.start - cut.end) < 0.012 || shift { cut.end = cut.start }
                }
            }
        }
    }

    override func scrollWheel(with event: NSEvent) {
        // Option-scroll zooms the picture under the pointer.
        if event.modifierFlags.contains(.option), let q = editor.layout.panel(at: pagePoint(event)), q.panel.picture != nil {
            editor.selection = .panels([q.id])
            let k = exp(event.scrollingDeltaY * 0.006)
            editor.editPanels("Zoom Picture", merge: "zoom-\(q.id)") { p in
                let z = p.picture?.zoom ?? 1
                p.picture?.zoom = max(1, min(8, z * k))
            }
            return
        }
        super.scrollWheel(with: event)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        if plain, let c = event.charactersIgnoringModifiers?.lowercased(), let t = Tool.allCases.first(where: { $0.key == c }) {
            editor.tool = t
            return
        }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.specialKey {
        case .leftArrow?: editor.nudge(-step, 0)
        case .rightArrow?: editor.nudge(step, 0)
        case .upArrow?: editor.nudge(0, -step)
        case .downArrow?: editor.nudge(0, step)
        case .delete?, .deleteForward?, .backspace?: editor.deleteSelection()
        case .carriageReturn?, .enter?: if let e = editor.selectedElements.first { startTyping(e) }
        case .pageUp?: editor.pageIndex = max(0, editor.pageIndex - 1)
        case .pageDown?: editor.pageIndex = min(editor.comic.pages.count - 1, editor.pageIndex + 1)
        case .tab?: cycle(1)
        case .backTab?: cycle(-1)
        default: if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) }
        }
    }

    override func cancelOperation(_ sender: Any?) { if editor.tool != .select { editor.tool = .select } else { editor.selection = .none } }

    /// Tab walks through panels and everything on them, so the whole page can be reached from the keyboard.
    private func cycle(_ step: Int) {
        let stops = editor.layout.panels.map { Editor.Selection.panels([$0.id]) } + editor.page.elements.map { .elements([$0.id]) }
        guard !stops.isEmpty else { return }
        let i = stops.firstIndex(of: editor.selection).map { ($0 + step + stops.count) % stops.count } ?? (step > 0 ? 0 : stops.count - 1)
        editor.selection = stops[i]
    }

    // MARK: Typing

    /// Goes on with the words under the pictures, or starts them.
    private func write(in room: CGRect) {
        if let b = editor.comic.told(on: editor.page) { startTyping(.balloon(b)) } else { editor.addBalloon(.plain, at: room.center) }
    }

    func startTyping(_ e: Element) {
        if case .sticker = e { return }
        editor.selection = .elements([e.id])
        editor.typing = e.id
    }

    private var typingText: String? {
        guard let id = editor.typing, let e = editor.element(id) else { return nil }
        switch e {
        case .balloon(let b): return b.text
        case .effect(let x): return x.text
        case .sticker: return nil
        }
    }

    private func syncTyping() {
        if let text = typingText {
            let isNew = window?.firstResponder !== typist
            if typist.string != text {
                let at = typist.selectedRange()
                typist.string = text
                typist.setSelectedRange(NSRange(location: min(at.location, (text as NSString).length), length: 0))
            }
            if isNew {
                window?.makeFirstResponder(typist)
                if editor.selectedEffect != nil {
                    typist.selectAll(nil)
                } else {
                    typist.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
                }
                blink?.invalidate()
                blink = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.caretOn.toggle()
                        self?.needsDisplay = true
                    }
                }
            }
        } else if blink != nil {
            blink?.invalidate()
            blink = nil
            if window?.firstResponder === typist { window?.makeFirstResponder(self) }
            dropEmptyBalloon()
        }
    }

    /// A balloon nobody typed into goes away again. Not while something can be redone, though: the words may be what was
    /// just undone, and any new change would take away the chance to get them back.
    private func dropEmptyBalloon() {
        guard editor.undo?.canRedo != true else { return }
        let empty = editor.page.elements.filter {
            if case .balloon(let b) = $0 { return b.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if case .effect(let e) = $0 { return e.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return false
        }.map(\.id)
        guard !empty.isEmpty else { return }
        editor.changePage("Delete") { $0.elements.removeAll { empty.contains($0.id) } }
    }

    private func typed() {
        guard let id = editor.typing, typingText != typist.string else { return }
        let text = typist.string
        editor.changePage("Typing", merge: "typing-\(id)") { page in
            guard let i = page.elements.firstIndex(where: { $0.id == id }) else { return }
            switch page.elements[i] {
            case .balloon(var b):
                b.text = text
                page.elements[i] = .balloon(b)
            case .effect(var e):
                e.text = text
                page.elements[i] = .effect(e)
            case .sticker: break
            }
        }
        showCaret()
    }

    private func showCaret() {
        caretOn = true
        needsDisplay = true
    }

    private func position(in b: Balloon, at p: CGPoint) -> Int {
        art.art(b, editor.comic.style).text.position(
            near: CGPoint(x: p.x - b.center.x, y: p.y - b.center.y), leftAligned: b.kind == .caption)
    }

    private func line(_ step: Int) -> Int? {
        guard let id = editor.typing, case .balloon(let b)? = editor.element(id) else { return nil }
        let t = art.art(b, editor.comic.style).text
        let c = t.caret(at: typist.selectedRange().location, leftAligned: b.kind == .caption)
        return t.position(near: CGPoint(x: c.x, y: c.y + CGFloat(step) * t.fontSize * 1.1), leftAligned: b.kind == .caption)
    }

    /// Insertion point and selection, in page coordinates.
    private func marks() -> (caret: CGRect, selection: [CGRect])? {
        guard let id = editor.typing, let e = editor.element(id) else { return nil }
        let r = typist.selectedRange()
        switch e {
        case .balloon(let b):
            let t = art.art(b, editor.comic.style).text
            let h = max(t.fontSize, 6) * 1.15
            let left = b.kind == .caption
            func at(_ i: Int) -> CGPoint {
                let c = t.caret(at: i, leftAligned: left)
                return CGPoint(x: b.center.x + c.x, y: b.center.y + c.y)
            }
            let a = at(r.location)
            let z = at(NSMaxRange(r))
            var boxes: [CGRect] = []
            if r.length > 0 {
                var i = r.location
                while i < NSMaxRange(r) {
                    let from = at(i)
                    var j = i
                    var to = from
                    while j < NSMaxRange(r), abs(at(j + 1).y - from.y) < 1 {
                        j += 1
                        to = at(j)
                    }
                    boxes.append(CGRect(x: from.x, y: from.y - h / 2, width: max(to.x - from.x, 1), height: h))
                    i = max(j + 1, i + 1)
                }
            }
            return (CGRect(x: z.x - 0.6, y: z.y - h / 2, width: 1.2, height: h), r.length > 0 ? boxes : (a == z ? [] : []))
        case .effect(let x):
            let q = art.art(x).bounds
            return (CGRect(x: x.center.x + q.maxX + 4, y: x.center.y + q.minY, width: 2, height: q.height), [])
        case .sticker: return nil
        }
    }

    private func drawCaret(_ ctx: CGContext) {
        guard let m = marks() else { return }
        ctx.setFillColor(NSColor.pencil.withAlphaComponent(0.3).cgColor)
        m.selection.forEach { ctx.fill($0) }
        guard caretOn, typist.selectedRange().length == 0 || editor.selectedEffect != nil else { return }
        if let e = editor.selectedEffect {
            ctx.saveGState()
            ctx.translateBy(x: e.center.x, y: e.center.y)
            ctx.rotate(by: e.rotation)
            ctx.translateBy(x: -e.center.x, y: -e.center.y)
            ctx.setFillColor(pencil)
            ctx.fill(m.caret)
            ctx.restoreGState()
        } else {
            ctx.setFillColor(pencil)
            ctx.fill(m.caret)
        }
    }

    private func caretInWindow() -> NSRect { marks().map { convert(viewRect($0.caret), to: nil) } ?? .zero }

    // MARK: Pasteboard

    static let elementType = NSPasteboard.PasteboardType("app.suddenly.elements")

    @objc func copy(_ sender: Any?) {
        let p = NSPasteboard.app
        let e = editor.selectedElements
        if !e.isEmpty, let data = try? JSONEncoder().encode(e) {
            p.clearContents()
            p.setData(data, forType: Self.elementType)
            p.setString(
                e.compactMap {
                    if case .balloon(let b) = $0 { return b.text }
                    if case .effect(let x) = $0 { return x.text }
                    return nil
                }.joined(separator: "\n"), forType: .string)
        } else if let id = editor.selectedPanels.first?.picture?.asset, let image = editor.store.image(id) {
            p.clearContents()
            p.writeObjects([NSImage(cgImage: image, size: .zero)])
        }
    }
    @objc func cut(_ sender: Any?) {
        copy(sender)
        editor.deleteSelection()
    }
    @objc func paste(_ sender: Any?) {
        let p = NSPasteboard.app
        if let d = p.data(forType: Self.elementType), let e = try? JSONDecoder().decode([Element].self, from: d) {
            let copies = e.map { $0.duplicated(offset: 14) }.filter {
                if case .sticker(let s) = $0 { return editor.store.data(s.asset) != nil }
                return true
            }
            editor.changePage("Paste") { $0.elements += copies }
            editor.selection = .elements(copies.map(\.id))
        } else if let sources = Self.pictures(on: p), !sources.isEmpty {
            let target = editor.selectedPanels.first?.id
            editor.importPictures(sources) { [editor] ids in editor.place(ids, at: target) }
        } else if let s = p.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            let q = editor.selectedPanels.first.flatMap { editor.layout.placed($0.id) }?.bounds ?? editor.comic.bounds
            let at = CGPoint(x: q.midX, y: q.minY + q.height * 0.25)
            let id = editor.addBalloon(Tone.guess(s), at: at, tip: editor.voice(near: at))
            editor.editBalloon("Paste", merge: "typing-\(id)") { $0.text = s }
            editor.typing = nil
        }
    }
    @objc func delete(_ sender: Any?) { editor.deleteSelection() }
    @objc override func selectAll(_ sender: Any?) {
        editor.selection =
            editor.page.elements.isEmpty ? .panels(editor.page.root.panels.map(\.id)) : .elements(editor.page.elements.map(\.id))
    }

    /// Whose card is being dragged in from the cast.
    static func member(on p: NSPasteboard) -> String? {
        p.string(forType: .string).flatMap { $0.hasPrefix("cast:") ? String($0.dropFirst(5)) : nil }
    }

    static func pictures(on p: NSPasteboard) -> [PictureSource]? {
        if let urls = p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls.flatMap(expand).map { .file($0) }
        }
        for t in [UTType.png, .jpeg, .heic, .tiff] {
            if let d = p.data(forType: NSPasteboard.PasteboardType(t.identifier)) { return [.data(d)] }
        }
        return nil
    }

    /// Folders stand for the pictures in them.
    static func expand(_ u: URL) -> [URL] {
        guard (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, u.pathExtension.isEmpty else { return [u] }
        let all =
            (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.contentTypeKey], options: .skipsHiddenFiles))
            ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .image) ?? false }.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    // MARK: Drops

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { draggingUpdated(s) }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation {
        let p = convert(s.draggingLocation, from: nil)
        // Of words, only the ones that stand for somebody in the cast.
        if s.draggingPasteboard.availableType(from: [.string]) != nil, Self.member(on: s.draggingPasteboard) == nil,
            Self.pictures(on: s.draggingPasteboard) == nil
        {
            return []
        }
        dropTarget =
            NSEvent.modifierFlags.contains(.option) ? nil : editor.layout.panel(at: CGPoint(x: p.x - Self.margin, y: p.y - Self.margin))?.id
        return .copy
    }
    override func draggingExited(_ s: NSDraggingInfo?) { dropTarget = nil }
    override func draggingEnded(_ s: NSDraggingInfo) { dropTarget = nil }

    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let v = convert(s.draggingLocation, from: nil)
        let p = CGPoint(x: v.x - Self.margin, y: v.y - Self.margin)
        let target = dropTarget
        if let name = Self.member(on: s.draggingPasteboard) {
            dropTarget = nil
            editor.enter(name, at: p)
            return true
        }
        // Holding Option drops the subject on top of the page, cut out of its background.
        let asSticker = NSEvent.modifierFlags.contains(.option)
        dropTarget = nil
        let finish: @MainActor ([PictureSource]) -> Void = { [editor] in
            editor.importPictures($0) { ids in
                if asSticker { ids.forEach { editor.addSticker($0, at: p) } } else { editor.place(ids, at: target) }
            }
        }
        if let sources = Self.pictures(on: s.draggingPasteboard) {
            finish(sources)
            return true
        }
        // Photos and some browsers promise files and write them when asked.
        guard let promises = s.draggingPasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
            !promises.isEmpty
        else { return false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Suddenly-\(UUID().uuidString)")
        let queue = OperationQueue()
        let group = DispatchGroup()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = NSLock()
        var urls: [Int: URL] = [:]
        for (i, promise) in promises.enumerated() {
            group.enter()
            promise.receivePromisedFiles(atDestination: folder, operationQueue: queue) { url, error in
                lock.lock()
                if error == nil { urls[i] = url }
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) { finish(urls.sorted { $0.key < $1.key }.map { .file($0.value) }) }
        return true
    }

    func choosePicture(for id: UUID?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose a picture for this panel. Extra pictures go into the other empty panels."
        panel.beginSheetModal(for: window!) { [editor] r in
            if r == .OK { editor.importPictures(panel.urls.map { .file($0) }) { editor.place($0, at: id) } }
        }
    }

    // MARK: Menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = pagePoint(event)
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ m: NSMenu? = nil, on: Bool = false, enabled: Bool = true, _ body: @escaping () -> Void) {
            let i = BlockItem(title, body)
            i.state = on ? .on : .off
            i.isEnabled = enabled
            (m ?? menu).addItem(i)
        }
        if let e = element(at: p) {
            if !editor.selectedElements.contains(where: { $0.id == e.id }) { editor.selection = .elements([e.id]) }
            if case .balloon(let b) = e {
                add("Edit Words") { [self] in startTyping(e) }
                let kinds = NSMenu()
                for k in Balloon.Kind.allCases {
                    add(k.name, kinds, on: b.kind == k) { [editor] in
                        editor.editBalloon("Change Balloon") {
                            $0.kind = k
                            if !k.isSaid {
                                $0.tails = []
                                $0.joinedTo = nil
                            }
                        }
                    }
                }
                let item = NSMenuItem(title: "Kind", action: nil, keyEquivalent: "")
                item.submenu = kinds
                menu.addItem(item)
                if b.kind.isSaid {
                    add("Add Tail") { [editor] in
                        editor.editBalloon("Add Tail") { $0.tails.append(Tail(tip: CGPoint(x: b.center.x - 30, y: b.center.y + 60))) }
                    }
                }
                if !b.tails.isEmpty { add("Remove Tail") { [editor] in editor.editBalloon("Remove Tail") { _ = $0.tails.popLast() } } }
            }
            if case .effect = e { add("Edit Words") { [self] in startTyping(e) } }
            if case .sticker(let s) = e {
                add("Flip") { [editor] in editor.editSticker("Flip") { $0.flipped.toggle() } }
                add("Stands in the Panel", on: s.within != nil) { [editor] in editor.stand(s.within == nil) }
            }
            if editor.canJoin { add("Join Balloons") { [editor] in editor.joinSelection() } }
            if editor.isJoined { add("Separate Balloons") { [editor] in editor.separateSelection() } }
            menu.addItem(.separator())
            add("Duplicate") { [editor] in editor.duplicateSelection() }
            add("Bring to Front") { [editor] in editor.reorder(toFront: true) }
            add("Send to Back") { [editor] in editor.reorder(toFront: false) }
            menu.addItem(.separator())
            add("Delete") { [editor] in editor.deleteSelection() }
        } else if let q = editor.layout.panel(at: p) {
            if !editor.selectedPanels.contains(where: { $0.id == q.id }) { editor.selection = .panels([q.id]) }
            add(q.panel.picture == nil ? "Choose Picture…" : "Replace Picture…") { [self] in choosePicture(for: q.id) }
            if !editor.comic.cast.isEmpty {
                let who = NSMenu()
                let there = editor.page.figures(in: q.id).compactMap(\.who)
                for m in editor.comic.cast {
                    add(m.name.asName, who, on: there.contains(m.name)) { [editor] in
                        editor.direct(who: there.contains(m.name) ? there.filter { $0 != m.name } : there + [m.name])
                    }
                }
                let item = NSMenuItem(title: "Who’s Here", action: nil, keyEquivalent: "")
                item.submenu = who
                menu.addItem(item)
            }
            if q.panel.picture != nil {
                add("Flip Picture") { [editor] in editor.editPanels("Flip Picture") { $0.picture?.flipped.toggle() } }
                add("Let the Subject Break the Border", on: q.panel.popsOut) { [editor] in
                    editor.editPanels("Break the Border") { $0.popsOut.toggle() }
                }
                add("Remove Picture") { [editor] in
                    editor.editPanels("Remove Picture") {
                        $0.picture = nil
                        $0.popsOut = false
                    }
                }
            }
            menu.addItem(.separator())
            add("Add Balloon") { [editor] in editor.addBalloon(.speech, at: p, tip: editor.voice(near: p)) }
            add("Add Caption") { [editor] in editor.addBalloon(.caption, at: p) }
            add("Add Sound Effect") { [editor] in editor.addEffect(at: p) }
            menu.addItem(.separator())
            add("Split Top and Bottom") { [editor] in editor.splitSelected(.across) }
            add("Split Left and Right") { [editor] in editor.splitSelected(.down) }
            add("Remove Panel", enabled: editor.page.root.panels.count > 1) { [editor] in editor.removeSelectedPanels() }
        } else {
            if let room = editor.layout.words, room.contains(p) {
                add("Write Here") { [self] in write(in: room) }
                menu.addItem(.separator())
            }
            add("Add Page") { [editor] in editor.addPage() }
            if editor.comic.front == nil { add("Add Cover") { [editor] in editor.putOn(.cover) } }
            if editor.comic.back == nil { add("Add Back Cover") { [editor] in editor.putOn(.back) } }
        }
        return menu
    }

    // MARK: Accessibility

    override func accessibilityLabel() -> String? { editor.pageLabel }
    override func accessibilityChildren() -> [Any]? {
        guard let window else { return [] }
        func item(_ r: CGRect, _ label: String, _ selected: Bool, _ role: NSAccessibility.Role) -> NSAccessibilityElement {
            let e = NSAccessibilityElement()
            e.setAccessibilityRole(role)
            e.setAccessibilityLabel(label)
            e.setAccessibilityParent(self)
            e.setAccessibilitySelected(selected)
            e.setAccessibilityFrame(window.convertToScreen(convert(viewRect(r), to: nil)))
            return e
        }
        let panels = editor.layout.panels.enumerated().map { i, p in
            item(
                p.bounds,
                "Panel \(i + 1)" + (p.panel.note.isEmpty ? (p.panel.picture == nil ? ", empty" : ", picture") : ", \(p.panel.note)"),
                editor.selection == .panels([p.id]), .image)
        }
        let rest = editor.page.elements.map { e -> NSAccessibilityElement in
            let on = editor.selectedElements.contains { $0.id == e.id }
            switch e {
            case .balloon(let b): return item(body(b), "\(b.kind.name): \(b.text.replacingOccurrences(of: "*", with: ""))", on, .staticText)
            case .effect(let x): return item(frame(of: e).boundingBoxOfPath, "Sound effect: \(x.text)", on, .staticText)
            case .sticker(let s): return item(frame(of: e).boundingBoxOfPath, s.who?.asName ?? "Cut-out picture", on, .image)
            }
        }
        return panels + rest
    }
}

/// A menu item that runs a closure.
final class BlockItem: NSMenuItem {
    private let body: () -> Void
    init(_ title: String, _ body: @escaping () -> Void) {
        self.body = body
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { body() }
}

/// Keeps the page in the middle when the window is larger than it.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposed)
        guard let d = documentView else { return r }
        if r.width > d.frame.width { r.origin.x = (d.frame.width - r.width) / 2 }
        if r.height > d.frame.height { r.origin.y = (d.frame.height - r.height) / 2 }
        return r
    }
}

/// The scrolling desk.
final class CanvasHost: NSView {
    let scroll = NSScrollView(), canvas: CanvasView
    /// Whether the page should keep filling the window as the window changes size.
    private(set) var fits = true
    var zoomed: ((CGFloat) -> Void)?

    init(_ editor: Editor) {
        canvas = CanvasView(editor)
        super.init(frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        let clip = CenteringClipView()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.documentView = canvas
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.2
        scroll.maxMagnification = 6
        scroll.drawsBackground = true
        scroll.backgroundColor = .desk
        scroll.automaticallyAdjustsContentInsets = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: scroll, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
                self?.fits = false
                self?.didZoom()
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        fitIfNeeded()
    }
    func fitIfNeeded() { if fits { fit(animated: false) } }

    func fit(animated: Bool = true) {
        fits = true
        let v = scroll.bounds.size
        let d = canvas.frame.size
        guard v.width > 40, v.height > 40 else { return }
        // The desk around the page can be cropped a little; the page can’t.
        let trim = CanvasView.margin * 1.1
        set(min(v.width / (d.width - trim), v.height / (d.height - trim)), at: CGPoint(x: d.width / 2, y: d.height / 2), animated: animated)
    }

    func zoom(by k: CGFloat) {
        fits = false
        set(scroll.magnification * k, animated: true)
    }
    func actualSize() {
        fits = false
        set(1, animated: true)
    }

    private func set(_ m: CGFloat, at center: CGPoint? = nil, animated: Bool) {
        let m = max(scroll.minMagnification, min(scroll.maxMagnification, m))
        let c = center ?? CGPoint(x: scroll.contentView.bounds.midX, y: scroll.contentView.bounds.midY)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup(
                {
                    $0.duration = 0.18
                    scroll.animator().setMagnification(m, centeredAt: c)
                }, completionHandler: { [weak self] in MainActor.assumeIsolated { self?.didZoom() } })
        } else {
            scroll.setMagnification(m, centeredAt: c)
            // AppKit leaves the position alone when the size doesn’t change.
            if let center {
                let b = scroll.contentView.bounds.size
                scroll.contentView.scroll(to: CGPoint(x: center.x - b.width / 2, y: center.y - b.height / 2))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            didZoom()
        }
    }

    private func didZoom() {
        canvas.needsDisplay = true
        zoomed?(scroll.magnification)
    }
}

extension NSPasteboard {
    #if DEBUG
    /// The clipboard. A run-through has one of its own, and leaves the person’s alone.
    @MainActor static let app = Rehearsal.isOn ? NSPasteboard.withUniqueName() : .general
    #else
    @MainActor static var app: NSPasteboard { .general }
    #endif
    func put(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}
