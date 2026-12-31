import CoreGraphics
import Foundation

/// One straight cut through a panel, like a knife through paper.
///
/// Positions are fractions of the parent's bounds, so inner cuts follow along when an outer one moves.
public struct Cut: Codable, Equatable, Sendable {
    /// `across` runs left to right and makes a top and a bottom; `down` runs top to bottom and makes a left and a right.
    public enum Axis: String, Codable, Sendable { case across, down }
    public var axis: Axis
    /// Position at the left end (across) or the top end (down).
    public var start: Double
    /// Position at the right end (across) or the bottom end (down).
    public var end: Double

    public init(_ axis: Axis, _ start: Double, _ end: Double? = nil) {
        self.axis = axis
        self.start = start
        self.end = end ?? start
    }

    public func line(in r: CGRect) -> (CGPoint, CGPoint) {
        switch axis {
        case .across: (CGPoint(x: r.minX, y: r.minY + r.height * start), CGPoint(x: r.maxX, y: r.minY + r.height * end))
        case .down: (CGPoint(x: r.minX + r.width * start, y: r.minY), CGPoint(x: r.minX + r.width * end, y: r.maxY))
        }
    }

    /// The cut that a line drawn between two page points makes in `r`.
    public init?(from a: CGPoint, to b: CGPoint, in r: CGRect) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        guard r.width > 1, r.height > 1, hypot(dx, dy) > 1 else { return nil }
        if abs(dx) * r.height >= abs(dy) * r.width {
            let y = { (x: CGFloat) in a.y + (x - a.x) / dx * dy }
            self.init(.across, (y(r.minX) - r.minY) / r.height, (y(r.maxX) - r.minY) / r.height)
        } else {
            let x = { (y: CGFloat) in a.x + (y - a.y) / dy * dx }
            self.init(.down, (x(r.minY) - r.minX) / r.width, (x(r.maxY) - r.minX) / r.width)
        }
    }

    func split(_ polygon: Polygon, gutter: CGFloat) -> (Polygon, Polygon) {
        let (a, b) = line(in: polygon.bounds)
        let len = max(a.distance(to: b), 0.001)
        // The normal points towards the second half: down for `across`, right for `down`.
        var n = CGVector(dx: -(b.y - a.y) / len, dy: (b.x - a.x) / len)
        if axis == .across ? n.dy < 0 : n.dx < 0 { n = CGVector(dx: -n.dx, dy: -n.dy) }
        let h = gutter / 2
        return (
            polygon.clipped(at: a.moved(-n.dx * h, -n.dy * h), normal: n),
            polygon.clipped(at: a.moved(n.dx * h, n.dy * h), normal: CGVector(dx: -n.dx, dy: -n.dy))
        )
    }
}

/// A page of panels as a tree of cuts. The layout can never overlap or leave holes.
public indirect enum PanelNode: Equatable, Sendable {
    case panel(Panel)
    case cut(id: UUID, Cut, PanelNode, PanelNode)

    public static func cut(_ cut: Cut, _ a: PanelNode, _ b: PanelNode) -> PanelNode { .cut(id: UUID(), cut, a, b) }

    public func forEachPanel(_ body: (Panel) -> Void) {
        switch self {
        case .panel(let p): body(p)
        case .cut(_, _, let a, let b):
            a.forEachPanel(body)
            b.forEachPanel(body)
        }
    }

    /// Panels in reading order.
    public var panels: [Panel] {
        var out: [Panel] = []
        forEachPanel { out.append($0) }
        return out
    }

    public func panel(_ id: UUID) -> Panel? { panels.first { $0.id == id } }

    public mutating func updatePanel(_ id: UUID, _ change: (inout Panel) -> Void) {
        switch self {
        case .panel(var p):
            if p.id == id {
                change(&p)
                self = .panel(p)
            }
        case .cut(let c, let cut, var a, var b):
            a.updatePanel(id, change)
            b.updatePanel(id, change)
            self = .cut(id: c, cut, a, b)
        }
    }

    public mutating func updateAllPanels(_ change: (inout Panel) -> Void) {
        switch self {
        case .panel(var p):
            change(&p)
            self = .panel(p)
        case .cut(let c, let cut, var a, var b):
            a.updateAllPanels(change)
            b.updateAllPanels(change)
            self = .cut(id: c, cut, a, b)
        }
    }

    public mutating func updateCut(_ id: UUID, _ change: (inout Cut) -> Void) {
        if case .cut(let c, var cut, var a, var b) = self {
            if c == id {
                change(&cut)
            } else {
                a.updateCut(id, change)
                b.updateCut(id, change)
            }
            self = .cut(id: c, cut, a, b)
        }
    }

    public mutating func replacePanel(_ id: UUID, with node: PanelNode) {
        switch self {
        case .panel(let p): if p.id == id { self = node }
        case .cut(let c, let cut, var a, var b):
            a.replacePanel(id, with: node)
            b.replacePanel(id, with: node)
            self = .cut(id: c, cut, a, b)
        }
    }

    /// Takes a panel out; its neighbour grows into the space. Returns false for the last panel on the page.
    @discardableResult
    public mutating func removePanel(_ id: UUID) -> Bool {
        guard case .cut(let c, let cut, var a, var b) = self else { return false }
        if case .panel(let p) = a, p.id == id {
            self = b
            return true
        }
        if case .panel(let p) = b, p.id == id {
            self = a
            return true
        }
        let removed = a.removePanel(id) || b.removePanel(id)
        self = .cut(id: c, cut, a, b)
        return removed
    }

    /// The same page with new identities, for duplicating.
    public func copied() -> PanelNode {
        switch self {
        case .panel(var p):
            p.id = UUID()
            return .panel(p)
        case .cut(_, let cut, let a, let b): return .cut(id: UUID(), cut, a.copied(), b.copied())
        }
    }

    /// Moves the contents of `panels` into this layout, in reading order.
    public func filled(with panels: [Panel]) -> PanelNode {
        var rest = panels[...]
        func fill(_ n: PanelNode) -> PanelNode {
            switch n {
            case .panel(let p): return .panel(rest.popFirst() ?? p)
            case .cut(let id, let cut, let a, let b):
                let first = fill(a)
                return .cut(id: id, cut, first, fill(b))
            }
        }
        return fill(self)
    }
}

extension PanelNode: Codable {
    private enum Keys: String, CodingKey { case panel, cut, id, first, second }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let p = try c.decodeIfPresent(Panel.self, forKey: .panel) {
            self = .panel(p)
            return
        }
        self = .cut(
            id: try c.decode(UUID.self, forKey: .id), try c.decode(Cut.self, forKey: .cut),
            try c.decode(PanelNode.self, forKey: .first), try c.decode(PanelNode.self, forKey: .second))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .panel(let p): try c.encode(p, forKey: .panel)
        case .cut(let id, let cut, let a, let b):
            try c.encode(id, forKey: .id)
            try c.encode(cut, forKey: .cut)
            try c.encode(a, forKey: .first)
            try c.encode(b, forKey: .second)
        }
    }
}

/// Where everything in a panel tree lands on the page.
public struct PageLayout: Sendable {
    public struct PlacedPanel: Identifiable, Sendable {
        public var panel: Panel
        public var polygon: Polygon
        /// The outline that is drawn: the polygon, run out to the paper's edge where the panel bleeds.
        public var outline: Polygon
        public var id: UUID { panel.id }
        public var bounds: CGRect { outline.bounds }
    }

    public struct PlacedCut: Identifiable, Sendable {
        public var id: UUID
        public var cut: Cut
        public var parent: CGRect
        public var a: CGPoint
        public var b: CGPoint
    }

    public var panels: [PlacedPanel] = []
    public var cuts: [PlacedCut] = []
    /// The room under the panels that a storybook keeps for its words.
    public var words: CGRect?

    public init(_ root: PanelNode, frame: CGRect, page: CGRect, gutter: CGFloat, rightToLeft: Bool = false) {
        func walk(_ node: PanelNode, _ polygon: Polygon) {
            switch node {
            case .panel(let p):
                panels.append(
                    PlacedPanel(panel: p, polygon: polygon, outline: p.bleeds ? Self.bled(polygon, frame: frame, page: page) : polygon))
            case .cut(let id, let cut, let a, let b):
                let (pa, pb) = cut.split(polygon, gutter: gutter)
                let (l0, l1) = cut.line(in: polygon.bounds)
                cuts.append(PlacedCut(id: id, cut: cut, parent: polygon.bounds, a: l0, b: l1))
                if rightToLeft && cut.axis == .down {
                    walk(b, pb)
                    walk(a, pa)
                } else {
                    walk(a, pa)
                    walk(b, pb)
                }
            }
        }
        walk(root, Polygon(frame))
    }

    static func bled(_ polygon: Polygon, frame: CGRect, page: CGRect) -> Polygon {
        Polygon(
            polygon.points.map { p in
                CGPoint(
                    x: abs(p.x - frame.minX) < 0.6 ? page.minX : abs(p.x - frame.maxX) < 0.6 ? page.maxX : p.x,
                    y: abs(p.y - frame.minY) < 0.6 ? page.minY : abs(p.y - frame.maxY) < 0.6 ? page.maxY : p.y)
            })
    }

    /// The panel a stroke runs through the most, wherever the stroke begins and ends.
    public func panel(crossedBy a: CGPoint, _ b: CGPoint) -> PlacedPanel? {
        let points = (0...60).map { i -> CGPoint in
            let t = CGFloat(i) / 60
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        let best = panels.map { p in (p, points.reduce(0) { $0 + (p.outline.contains($1) ? 1 : 0) }) }.max { $0.1 < $1.1 }
        return best.flatMap { $0.1 > 0 ? $0.0 : nil }
    }

    public func panel(at p: CGPoint) -> PlacedPanel? { panels.first { $0.outline.contains(p) } }
    public func placed(_ id: UUID) -> PlacedPanel? { panels.first { $0.id == id } }

    /// The panel nearest to a point, for balloons that hang over a border.
    public func panel(near p: CGPoint) -> PlacedPanel? { panel(at: p) ?? panels.max { $0.polygon.clearance(p) < $1.polygon.clearance(p) } }
}

extension Comic {
    /// The part of this page that its panels are laid out in. In a storybook the words take some of it.
    public func frame(of page: Page) -> CGRect {
        var r = frame
        if let part = page.words { r.size.height *= 1 - min(max(part, 0), 0.9) }
        return r
    }

    /// `bleed` is how much larger the paper is than the page, on every side.
    public func layout(_ page: Page, bleed: CGFloat = 0) -> PageLayout {
        let room = frame(of: page)
        var paper = bounds.insetBy(dx: -bleed, dy: -bleed)
        // Pictures run off three sides of the paper, never under the words.
        if page.words != nil { paper.size.height = room.maxY - paper.minY }
        var l = PageLayout(page.root, frame: room, page: paper, gutter: style.gutter, rightToLeft: style.rightToLeft)
        if page.words != nil {
            let top = room.maxY + min(style.gutter, (frame.maxY - room.maxY) * 0.2)
            l.words = CGRect(x: frame.minX, y: top, width: frame.width, height: max(0, frame.maxY - top))
        }
        return l
    }
}
